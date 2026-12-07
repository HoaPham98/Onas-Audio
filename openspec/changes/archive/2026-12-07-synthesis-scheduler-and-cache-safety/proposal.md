# Proposal

## Why

Two independent Dart controllers (`ChapterPlaybackCoordinator` for live playback/lookahead and `PreRenderQueueController` for background offline chapter preparation) currently call `SpeechEngineService.synthesizeToWav` and `initEngine` concurrently without coordination against `crates/onas-core`'s single-worker `synth_busy` lock (`"Synthesis already in progress"`). Furthermore, `ChapterPlaybackCoordinator.startChapterPlayback` unconditionally invokes global `cancelSynthesis()` before checking the cache, aborting active background synthesis with `StateError` / `Bad state` even when the target chapter already has cached utterances, while `AudioCacheManager.assembleChapterArchive` deletes per-utterance WAV files that an active Path B playlist may still be playing.

## What Changes

- **Shared `SynthesisScheduler` (Cache-Through Priority Queue + Preemption + Deduplication)**: Introduce a single Dart-level `SynthesisScheduler` with `high` (live playback, lookahead, voice preview) and `low` (background offline pre-render) priority lanes, serialized `ensureEngineReady`, owner-scoped cancellation (`cancelOwner`), in-flight job deduplication with automatic `low -> high` priority promotion, typed `SynthesisPreemptedException` for silent background retry, and a unified `getOrSynthesizeUtterance` Cache-Through gate (cache-first check -> priority queue + dedupe -> double-check cache before Rust -> auto-record cache & telemetry).
- **Coordinated Playback & Background Pre-Render**: Route all `synthesizeToWav` and `initEngine` calls in `ChapterPlaybackCoordinator`, `PreRenderQueueController`, and `TtsController` through `SynthesisScheduler`; remove blind global `cancelSynthesis()` from `startChapterPlayback` and `stop`; align `ChapterPlaybackCoordinator` packing config with persisted `AppSettings.packingConfig`; batch-load cached chapter utterances in one query (`lookupChapterUtteranceCaches`); and stream cache-completion notifications (`onUtteranceCached`) so background pre-render seamlessly feeds live playback.
- **Slow-Device Pre-Render Reuse (Option 2)**: When `shouldPrerenderChapter` is active (`avgRTF >= 1.30` under `Auto` or `alwaysPrerender`), wait for full `chapter.wav` assembly before starting playback while reusing already-cached utterances and joining/promoting any in-flight background utterance via deduplication rather than restarting synthesis from zero.
- **Active-Chapter Fragment Protection & Pre-Render Fragment Pinning**: Add `protectChapterUtterances` / `releaseChapterUtterances` to `AudioCacheManager` so `assembleChapterArchive` persists the merged `chapter.wav` archive immediately while deferring deletion of per-utterance WAV files and `UtteranceAudioCache` rows until Path B playback leaves that chapter, and record background pre-rendered utterance fragments with `pinned: true` so the `500 MB` LRU quota never evicts earlier fragments mid-chapter.

## Capabilities

### New Capabilities

<!-- None -->

### Modified Capabilities

- `chapter-playback-coordinator`: Require all TTS engine initialization and synthesis calls to execute serially through a shared priority scheduler supporting `high`/`low` lanes, owner-scoped cancellation, in-flight utterance deduplication with priority promotion, preemption-safe background retry, and slow-device full-chapter archive reuse (Option 2).
- `tee-streaming-audio-cache`: Require `AudioCacheManager` to retain per-utterance WAV files and DB cache rows while a chapter is actively protected by Path B playback even after `assembleChapterArchive` completes, pin in-progress background pre-render utterance fragments against `500 MB` LRU eviction, and provide single-query chapter cache lookup.

## Impact

- **Architecture & C ABI Contracts**: **No breaking changes and no Rust or C++ changes.** `crates/onas-core` (`engine.rs`, `api.rs`, `ffi.rs`), `audio.cpp` C ABI (`>= 0.5.0`), `hook/build.dart`, and FRB bindings remain untouched; all scheduling, preemption, deduplication, and cache protection reside in `apps/onas_app/lib/`.
- **Affected Dart Files**:
  - New: `apps/onas_app/lib/services/synthesis_scheduler.dart`
  - Modified: `apps/onas_app/lib/data/audio_cache_manager.dart`, `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`, `apps/onas_app/lib/controllers/prerender_queue_controller.dart`, `apps/onas_app/lib/controllers/player_controller.dart`, `apps/onas_app/lib/controllers/tts_controller.dart`, `apps/onas_app/lib/main.dart`
- **OKF References**:
  - `knowledge/architecture/monorepo-flutter-rust.md` (documents the single-worker `audiocpp_session` constraint in `onas-core` and file-based Dart playback/cache ownership).
  - `knowledge/engine/vieneu-v3-turbo-capi.md` (documents `audiocpp` C ABI `>= 0.5.0` single-stream synthesis constraint).
  - `knowledge/devops/cicd-native-assets.md` (confirms native binaries stay untouched by pure-Dart changes).
