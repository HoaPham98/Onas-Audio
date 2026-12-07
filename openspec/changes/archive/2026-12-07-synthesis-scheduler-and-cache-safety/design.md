# Design

## Context

See `proposal.md` for motivation. Under `crates/onas-core/src/engine.rs` (`knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`), `audiocpp_session` runs on a single `audiocpp-tts-worker` thread guarded by an atomic `synth_busy` flag: any overlapping `init_engine` or `synthesize_to_wav` call fails immediately with `"Engine is currently busy"` or `"Synthesis already in progress"`. Per `knowledge/devops/cicd-native-assets.md`, `audio.cpp` is consumed as a prebuilt native binary (`AUDIOCPP_BIN_DIR` / `hook/build.dart`) and is never compiled from source during Flutter builds.

## Goals / Non-Goals

**Goals:**
- Serialize all Dart-to-Rust `initEngine` and `synthesizeToWav` calls across `ChapterPlaybackCoordinator`, `PreRenderQueueController`, and `TtsController` without modifying Rust (`crates/onas-core`) or C++ (`audio.cpp` ABI `>= 0.5.0`).
- Support concurrent live playback/streaming and background offline pre-rendering on the same chapter or adjacent chapters with zero `Bad state` busy/cancel collisions.
- Preserve Option 2 under slow-device pre-render mode (`avgRTF >= 1.30` or `alwaysPrerender`): wait for full `chapter.wav` assembly while reusing already-cached utterances and promoting any in-flight background utterance via deduplication.
- Prevent mid-playback deletion of per-utterance WAV files when background pre-render assembles a chapter archive while Path B is still playing that chapter.

**Non-Goals:**
- Spawning multiple `EngineManager` / `LoadedSession` instances in Rust (which would double ~240 MB model + KV-cache memory on mobile/iGPU devices).
- Changing `audio.cpp` C ABI or compiling `audio.cpp` from source inside `hook/build.dart`.
- Adding a standalone background isolate for TTS inference (FRB calls already execute off the UI isolate via Rust's worker thread).

## Decisions

### 1. Shared Dart `SynthesisScheduler` with Two Priority Lanes & Cache-Through Entry Point
Create `apps/onas_app/lib/services/synthesis_scheduler.dart` wrapping `SpeechEngineService` alongside optional `AudioCacheManager` and `EngineTelemetryTracker`:
- **Lanes**: `SynthesisPriority.high` (foreground live playback, lookahead, Option 2 chapter prep, voice preview) and `SynthesisPriority.low` (background `PreRenderQueueController`).
- **Single Serial Pump**: A single internal `_pump()` loop executes at most one active engine operation (`initEngine` or `synthesizeToWav`) at a time, guaranteeing `crates/onas-core`'s `synth_busy` is never contended.
- **Unified Cache-Through Gate (`getOrSynthesizeUtterance`)**: For chapter utterances (`PreRenderQueueController`, `ChapterPlaybackCoordinator` streaming lookahead, Path A-PreRender, and warmup), `SynthesisScheduler.getOrSynthesizeUtterance(...)`:
  1. Checks `AudioCacheManager.lookupUtteranceCache` before enqueueing (`<1ms` disk/DB hit, zero engine call); if `pinned: true` is requested on a hit (e.g., background pre-render encountering a previously streamed unpinned utterance), ensures the row is pinned.
  2. Joins or enqueues a serialized job keyed by `dedupeKey = '$chapterId::$uttId::$voiceId::$packingSignature'`.
  3. Performs a second `lookupUtteranceCache` check right before invoking Rust `synthesizeToWav` in case a concurrent earlier task just persisted the file.
  4. Executes `synthesizeToWav`, records telemetry into `EngineTelemetryTracker`, commits `AudioCacheManager.recordUtteranceCache(..., pinned: pinned)`, and emits `onUtteranceCached`.
- **Raw `synthesizeToWav` Path**: Kept on `SynthesisScheduler` for non-chapter ephemeral synthesis such as voice preview (`TtsController.speak`) so it still serializes and preempts `low` jobs cleanly.
- **Serialized Engine Initialization**: `ensureEngineReady(...)` runs inside the same serialized loop (short-circuiting immediately when `getStatus()` is already `ready` or `synthesizing`), preventing `initEngine` from colliding with background `synthesizeToWav`.

*Alternative rejected*: Pausing `PreRenderQueueController` globally whenever `PlayerController` plays (Direction A). Rejected because Direction A stalls background caching even when playing already-cached chapters or when the lookahead buffer has spare time between utterances.

### 2. Reference-Counted Owners, Owner-Scoped Cancellation, and In-Flight Deduplication
Each scheduled `_SynthJob` holds:
- Optional `String? dedupeKey` formatted as `'$chapterId::$uttId::$voiceId::$packingSignature'`.
- `Map<String, Completer<rust_api.WavCacheInfo?>> waiters` keyed by `ownerId` (e.g., `'playback'`, `'prerender'`, `'preview'`).
- Mutable `SynthesisPriority priority` and flags `preemptRequested` / `cancelRequested`.

Rules:
- **Deduplication + Promotion**: If an incoming call specifies a non-null `dedupeKey` matching an active or queued job, it attaches its `ownerId` waiter to that job instead of enqueueing a second synthesis. If the incoming request is `high` while the existing job is `low`, the scheduler promotes the job to `high` (moving it from `_lowQueue` to `_highQueue` if queued, or keeping an active job running uninterrupted).
- **Owner-Scoped `cancelOwner(ownerId)`**: Removes `ownerId` from all queued/active `waiters` and resolves only that owner's `Completer` with `SynthesisCancelledException`. A queued job is dropped only when `waiters.isEmpty`; the active job invokes `_speech.cancelSynthesis()` **only** when `waiters.isEmpty`. `ChapterPlaybackCoordinator.startChapterPlayback` and `stop` call `cancelOwner('playback')` instead of global `_speech.cancelSynthesis()`, eliminating Layer-1 blind cancellations against `PreRenderQueueController`.

### 3. Hard Preemption with `SynthesisPreemptedException`
When a `high` request arrives (without matching the active `low` job's `dedupeKey`) while a distinct `low` job is executing:
1. Mark `_activeJob.preemptRequested = true` and call `_speech.cancelSynthesis()`.
2. If Rust returns `null` (cancelled) or throws an abort error while `preemptRequested` is set, resolve remaining `'prerender'` waiters with `SynthesisPreemptedException` and immediately run `_highQueue`.
3. Edge race: If Rust completes the `low` utterance normally (`info != null`) before the cancel signal arrives, resolve `_activeJob` normally with `info` so finished synthesis work is preserved, then immediately run `_highQueue`.
4. `PreRenderQueueController` catches `SynthesisPreemptedException`, leaves `_currentUttDone` intact, and waits until the high lane drains (`waitForHighPriorityIdle()` or yields cleanly and retries the same utterance) without setting `_errorMessage`.

### 4. Option 2 Slow-Device Pre-Render, Batch Lookup & Live Cache Feed
- **Packing Config Consistency**: Both `ChapterPlaybackCoordinator` and `PreRenderQueueController` load `settings.packingConfig` from `AudiobookRepository` so `packingSignature` cache keys always match.
- **Batch Chapter Cache Lookup**: Add `AudioCacheManager.lookupChapterUtteranceCaches({required String chapterId, required String voiceId, required String packingSignature})` returning `Map<String, UtteranceAudioCacheData>` in one SQLite query + file existence filter so Option 2 and Path B startup compute initial cached progress (e.g., `14 / N`) without N+1 SQLite queries.
- **Live Utterance Notifications**: `AudioCacheManager.recordUtteranceCache` emits `({String chapterId, String utteranceId, String voiceId, String packingSignature})` on a broadcast `onUtteranceCached` stream. When Path B playback is active on that `chapterId`, `ChapterPlaybackCoordinator` triggers `_appendAvailableUtterances()` so background-synthesized segments append directly into the live playlist.
- **Option 2 in Path A-PreRender**: `_prerenderFullChapterArchive` loads cached speakable utterances once via `lookupChapterUtteranceCaches` (initializing `onPrerenderProgress(cachedCount, total)` accurately — e.g., `14 / N`), skips cached entries, submits uncached entries through `SynthesisScheduler.getOrSynthesizeUtterance` with `SynthesisPriority.high` and the shared `dedupeKey` (reusing/promoting any active Ch. 22 utterance from `PreRenderQueueController`), and waits for `assembleChapterArchive` before starting audio output.

### 5. Active-Chapter & In-Progress Pre-Render Fragment Protection (`AudioCacheManager`)
- **In-Progress Pre-Render Pinning**: `PreRenderQueueController` invokes `SynthesisScheduler.getOrSynthesizeUtterance(..., pinned: true)` so earlier fragments (`0..13`) cannot be evicted by `enforceLruBudget()` (`500 MB`) while later fragments are still synthesizing.
- `AudioCacheManager` tracks `_protectedChapterRefCounts: Map<String, int>` via `protectChapterUtterances(chapterId)` / `releaseChapterUtterances({required String chapterId, required String voiceId, required String packingSignature})`.
- `ChapterPlaybackCoordinator` calls `protectChapterUtterances(chapterId)` upon entering Path B and releases the previous chapter when transitioning chapters, stopping, or disposing.
- Inside `assembleChapterArchive`, the merged `chapter.wav` and `chapterAudioArchives` row are always committed immediately (preserving `pinned`). Deletion of `utteranceAudioCache` rows and fragment `.wav` files runs immediately only if `(_protectedChapterRefCounts[chapterId] ?? 0) == 0`; otherwise cleanup is deferred and executed automatically when `releaseChapterUtterances` decrements the count back to `0`.

## Risks / Trade-offs

- **Transient Disk Space While Chapter Is Active + Archived** → If background pre-render completes `chapter.wav` while Path B is still playing fragments of that same chapter, both `chapter.wav` and the fragments stay on disk briefly (~10–25 MB for one chapter) until playback exits the chapter, after which `releaseChapterUtterances` deletes the fragments.
- **Frequent Preemption on Slow Devices (`RTF >= 1.30`)** → On slow devices streaming under `alwaysStream` override while pre-render is queued, high-priority lookahead preempts slow background work repeatedly. Mitigation: `SynthesisPreemptedException` yields briefly until `scheduler.hasPendingHighWork` is false before retrying the background utterance, preventing spin-thrashing.
- **Caller Cancellation During Deduplication** → Releasing `cancelOwner` only cancels `Future` waiters for that owner without disrupting co-owners; callers catching `SynthesisCancelledException` treat it as a clean cooperative stop rather than a surfaced playback error.
