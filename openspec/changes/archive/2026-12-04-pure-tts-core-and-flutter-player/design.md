# Design

## Context

See [proposal.md](proposal.md) for motivation and capability boundaries. Currently, `crates/onas-core` (`EngineManager`) runs both `SynthWorker` (`audio.cpp` + `sea-g2p-rs`) and `PlaybackWorker` (`cpal` + `ringbuf` + `WsolaTimeStretcher`), forcing `ChapterPlaybackCoordinator` in Dart to coordinate two Rust worker threads over multiple overlapping commands (`speakWithCache`, `synthesizeToWav`, `playWavFile`, `awaitPlaybackIdle`).

Constraints from `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`:
- `audio.cpp` C ABI `>= 0.5.0` remains unmodified, and `apps/onas_app/hook/build.dart` continues linking prebuilt `libaudiocpp` binaries without compiling C++ from source.
- `audiocpp_session` is not thread-safe and MUST stay isolated on a single Rust worker thread (`SynthWorker`).
- `crates/onas-core` remains stateless with respect to SQLite, EPUB parsing, and UI state.

## Goals / Non-Goals

**Goals:**
- Reduce `crates/onas-core` strictly to single-worker 1x TTS synthesis (`G2pFrontend` + `audio.cpp`) and pure-Rust WAV utilities (`AtomicWavWriter`, `merge_chapter_wav`, `write_silence_wav`).
- Implement `AudioPlayerBackend` with two selectable file-based implementations (`JustAudioPlayerBackend` via `just_audio` + `just_audio_media_kit` + `audio_session`, and `SoLoudPlayerBackend` via `flutter_soloud >= 4.0.0` + `signalsmith-stretch`) orchestrated by `SwitchableAudioPlayerBackend` over 100% local files, with zero loopback HTTP proxy (`127.0.0.1`).
- Support true pause/resume, gapless dynamic playlists with baked-in silences (no `Future.delayed` gaps), pitch-preserving speed (`0.8x-2.0x`), real-time `(segmentId, positionMs, durationMs)` tracking, direct `chapter.wav` archive replay with fragment cleanup, and hybrid-timeline millisecond seeking.

**Non-Goals:**
- OS lock-screen/notification/CarPlay/Android Auto media-session integration via `audio_service` (will wrap `JustAudioPlayerBackend` cleanly in a follow-up change without touching `onas-core` or `ChapterPlaybackCoordinator`).
- Lossy Opus/M4A transcoding of chapter archives (deferred to a separate archive-compression change).
- Modifying `audio.cpp` C ABI (`0.5.0`) to add mid-utterance stream cancellation.

## Architecture Overview

```text
+-----------------------------------------------------------------------------+
| LAYER 1: Flutter / Dart (Orchestrator + UI + Persistence)                   |
|                                                                             |
|  PlayerController / TtsController                                           |
|    |                                                                        |
|    +---> ChapterPlaybackCoordinator                                         |
|    |       - Hybrid Timeline Map (cached WAV ms + estimated ms)             |
|    |       - Bounded Lookahead (N = 2) + Next-Chapter Warmup                |
|    |       - AudioCacheManager (Drift SQLite + 500MB LRU + archive cleanup) |
|    |                                                                        |
|    +---> SwitchableAudioPlayerBackend (AppSettings: just_audio | soloud)    |
|            |-- JustAudioPlayerBackend (just_audio + MediaKit + AudioSession)|
|            +-- SoLoudPlayerBackend (flutter_soloud + signalsmith-stretch)   |
|            (100% local files, ZERO 127.0.0.1 HTTP proxy, true pause/seek)   |
+------------------------------------+----------------------------------------+
                                     | FRB v2 (Native Assets)
                                     v
+-----------------------------------------------------------------------------+
| LAYER 2: crates/onas-core (Stateless 1x TTS & WAV Utility Engine)           |
|                                                                             |
|  EngineManager -> Single SynthWorker Thread                                 |
|    - Owns LoadedSession (audiocpp) + G2pFrontend (sea-g2p-rs)               |
|    - synthesize_to_wav(text, path, trailing_pause_ms) -> .wav.tmp -> .wav   |
|    - cancel_synthesis() -> discard .tmp                                     |
|    - Pure-Rust wav_cache: merge_chapter_wav() & write_silence_wav()         |
|    - Emits EngineStatus & StreamingMetricsEvent (no cpal / ringbuf / wsola) |
+-----------------------------------------------------------------------------+
```

## Decisions

### 1. Strip Playback from `crates/onas-core`
- **Choice**: Remove `cpal` and `ringbuf` from `crates/onas-core/Cargo.toml`, delete `crates/onas-core/src/audio.rs` and `crates/onas-core/src/wsola.rs`, and remove `PlaybackWorker`, `speak`, `speak_with_cache`, `play_wav_file`, `set_playback_speed`, and `await_playback_idle`. Move the minimal `to_mono` and linear `resample_mono_f32` helpers needed for WAV I/O directly into `crates/onas-core/src/wav_cache.rs`.
- **Rust FRB API Surface (`crates/onas-core/src/api.rs`)**:
  - `default_asset_root()`, `check_assets(asset_root)`, `get_status()`, `init_engine(asset_root, threads)`
  - `synthesize_to_wav(text, cache_wav_path, trailing_pause_ms)` -> `Result<Option<WavCacheInfo>, String>`
  - `cancel_synthesis()` -> `Result<(), String>`
  - `merge_chapter_wav(segments, output_path, default_sample_rate)` -> `Result<MergedChapterInfo, String>`
  - `write_silence_wav(output_path, duration_ms, sample_rate)` -> `Result<WavCacheInfo, String>`
  - `subscribe_status(sink)`, `subscribe_metrics(sink)`
- **Rationale**: Eliminates dual-worker synchronization complexity and single-enum `EnginePhase` ambiguity; `onas-core` focuses strictly on 1x TTS synthesis and WAV assembly.
- **Alternative Considered**: Keeping a separate Rust `onas-player` module for Desktop (`cpal` + WSOLA) and using `just_audio` only on Mobile (Hybrid). Rejected per user decision (Direction B) to avoid maintaining two player backends and two time-stretching implementations across platforms.

### 2. 100% File-Based `AudioPlayerBackend` (`just_audio` + `just_audio_media_kit` + `audio_session`)
- **Choice**: Define an abstract `AudioPlayerBackend` in `apps/onas_app/lib/services/audio_player_backend.dart` and implement `JustAudioPlayerBackend` backed exclusively by `AudioSource.file(...)` (never `StreamAudioSource` or `127.0.0.1` HTTP servers). Initialize `JustAudioMediaKit.ensureInitialized()` for Windows/Linux in `main.dart` and configure `AudioSession.instance` with `AudioSessionConfiguration.speech()` to handle OS interruptions and audio ducking.
- **Gapless Queueing & Segment Metadata**: Manage a dynamic playlist using `just_audio`'s playlist API (`ConcatenatingAudioSource` / `AudioPlayer` playlist methods pinned cleanly to compatible package versions in `pubspec.yaml`). Attach a typed `PlaybackSegmentTag` (`bookId`, `chapterId`, `utteranceIndex`, `firstSentenceOrder`, `lastSentenceOrder`, `isArchive`, `archiveOffsets`) per playlist item so position/index streams map deterministically back to Reader highlights.
- **Rationale**: A loopback HTTP proxy (`127.0.0.1`) is vulnerable to iOS background socket reclamation during pauses and `AVPlayer` `Range` probing stalls on un-sized WAV streams. Since `VieNeu-TTS v3 Turbo` runs at `RTF ~0.25-0.35`, completed lookahead WAV files are ready well ahead of playback, giving native gapless playback, `0.8x-2.0x` pitch-preserving time-stretching, true pause/resume, and future `audio_service` compatibility.

### 3. Silence Baking (No `Future.delayed` Gaps) & Avoiding Double Silence
- **Choice**:
  - For speakable utterances with `utt.pauseMs > 0`, pass `trailingPauseMs: utt.pauseMs` into `synthesize_to_wav`, writing `trailing_pause_ms` of zero-PCM directly before finalizing `.wav.tmp -> .wav`.
  - For non-speakable `PauseSegment`s (e.g., `500 ms` or `800 ms` scene dividers), generate once and reuse `<cacheRoot>/silence_<ms>.wav` via `write_silence_wav`.
  - When `AudioCacheManager.assembleChapterArchive` builds `MergeSegmentRequest` items for speakable utterances that already have `trailingPauseMs` baked into their `.wav` files, pass `pauseMs: 0` so `merge_chapter_wav` does not insert a second silence gap! Only non-speakable `PauseSegment`s (`wavPath: null`) carry `pauseMs > 0` during chapter merge.
- **Rationale**: Baking pauses into audio files eliminates `Future.delayed` timers between utterances—which cause audible hitches, drift under playback speed changes, and risk OS background suspension when the audio session goes idle—while naturally scaling pause durations with `just_audio` speed.

### 4. Chapter Archive Direct Playback & Fragment Cleanup
- **Choice**:
  - At the start of `ChapterPlaybackCoordinator.startChapterPlayback`, check `AudioCacheManager.lookupChapterArchive(...)`. If a valid `chapter.wav` archive exists on disk with matching `offsets`, load that single `AudioSource.file(archive.filePath)` into `AudioPlayerBackend`, seek to `archive.offsets[startIdx].startMs + startOffsetMs`, and map `positionStream` via binary search over `archive.offsets` to update sentence-range highlights.
  - Once `assembleChapterArchive` completes and records `chapter_audio_archives`, delete the chapter's redundant per-utterance `.wav` files and `utterance_audio_cache` DB rows (inside a Drift transaction + quiet file cleanup) while preserving `pinned` status on the chapter archive.
- **Rationale**: Fixes the current disk-duplication gap where `chapter.wav` was assembled at chapter end but never played back and fragments were never cleaned up.

### 5. Real Position Clock & Hybrid Timeline Seek
- **Choice**:
  - `JustAudioPlayerBackend` emits `Stream<PlaybackPositionSnapshot>` containing `(segmentId, positionMs, durationMs, isPlaying, completed)`.
  - `ChapterPlaybackCoordinator` builds a `List<int> _utteranceDurationsMs` table per chapter initialized from cached WAV `durationMs` (for cached entries) and syllable/word-based duration estimates (~3.0 Vietnamese syllables/sec plus `pauseMs`) for uncached entries, updating each slot as lookahead WAVs finish synthesizing.
  - `seekRelativeMs(deltaMs)` computes `currentChapterMs = sum(durations[0..activeIdx-1]) + currentPositionMs`, clamps to `[0, totalChapterMs]`, resolves `(targetIdx, inUttOffsetMs)`, and either seeks `O(1)` inside the active `chapter.wav` or already-queued playlist items, or calls `cancelSynthesis()`, resets the playlist at `targetIdx`, synthesizes `targetIdx` (if uncached), and restarts `N = 2` lookahead from `targetIdx + 1`.
- **Rationale**: Replaces the coarse `deltaMs / 4000` utterance-only fallback and start-of-utterance seek bias with millisecond-accurate seeking grounded in actual audio clock position.

### 6. Cold-Start Latency & Preemption Caveat
- **Choice**: On an uncached cold start, `SynthWorker` completes `U_0.wav` (~0.5-1.0s at `RTF ~0.3` with `isBuffering = true`), loads it into `AudioPlayerBackend`, and immediately starts `N = 2` lookahead (`U_1`, `U_2`) so all subsequent transitions are `0 ms` gapless.
- **Caveat (`audio.cpp` ABI `0.5.0`)**: Because `audiocpp_stream_event_callback` returns `void`, `cancel_synthesis()` immediately halts WAV writing and removes `.wav.tmp`, while the synchronous `audiocpp_stream_start` call finishes generating the in-flight utterance (~0.5-1.5s worst case) before `SynthWorker` processes the next command. Mid-stream C++ callback cancellation remains a future `audio.cpp` ABI `0.6.0` enhancement.

### 7. Dual Selectable Backend (`SoLoudPlayerBackend` + `SwitchableAudioPlayerBackend`) for A/B Comparison
- **Choice**:
  - **`SoLoudPlayerBackend`** (`flutter_soloud >= 4.0.0`): Lazily calls `SoLoud.instance.init()` on first use. Loads local WAV files directly via `loadFile()` while preloading the next queued file (`preload` / `AudioSource`) to transition seamlessly between segments and disposing completed `AudioSource` handles to avoid memory leaks. Applies pitch-preserving speed (`0.8x-2.0x`) using `pitchShiftFilter.timeStretch()` backed by `signalsmith-stretch` + `pffft` SIMD (deactivating the filter cleanly at `1.0x` for zero-cost passthrough). Supports true pause/resume (`setPause`), millisecond seeking (`seek`), and position polling (`getPosition` / `getLength`) feeding `PlaybackPositionSnapshot`.
  - **`SwitchableAudioPlayerBackend`**: Implements `AudioPlayerBackend` with a single stable broadcast `positionStream` for `ChapterPlaybackCoordinator` and `TtsController`, lazy-initializing only the active backend (`just_audio` or `soloud`) to avoid OS audio-session / WASAPI device contention. When switching engines in `VoicesEngineScreen`, it cleanly calls `stop()` and `dispose()` on the outgoing backend before activating the new one, and persists `audioPlayerEngine` in Drift's key-value `AppSettings` table (zero DB schema migration).
- **Rationale**: Allows direct side-by-side listening evaluation of `just_audio` (`AVPlayer`/`ExoPlayer`/`libmpv`) vs `flutter_soloud` (`signalsmith-stretch`) on Vietnamese tones (`0.8x-2.0x`), gapless transitions, and seek responsiveness without changing any coordinator, cache, or Rust code.

### 8. Single-Loop Bounded Prefetch Pump & Tail-Stall Recovery
- **Choice**:
  - **Replace `_inFlightPrefetch` + `Future.wait(prev)` chaining with a single serial `_pumpPrefetchLoop` in `ChapterPlaybackCoordinator`**: Track a single active prefetch loop guarded by `_prefetchGeneration`. In each iteration, resolve the first uncached speakable target strictly within `[_activeUtteranceIndex + 1 .. _activeUtteranceIndex + lookaheadCount]`, wait if `SynthWorker` is briefly busy, synthesize & record cache, and run a unified `_syncQueueWithCache()` helper so `_nextAppendUtteranceIndex` never stalls or skips segments. Only once all remaining speakable utterances in the active chapter within the lookahead window are cached (and end-of-chapter sleep timer is off) synthesize utterance `0` of the next chapter directly within that same serial loop—eliminating `_scheduleNextChapterWarmup`'s self-awaiting `_waitActivePrefetch()` deadlock completely.
  - **Diagnostics & Error Recovery**: Remove silent `catch (_) {}` in `_runPrefetchSingle`; emit `debugPrint` diagnostics on synthesis failures, perform a single retry on transient busy/phase errors, and propagate unrecoverable errors or skip corrupted un-synthesizable spans deterministically so playback never freezes silently at segment 2.
  - **Append-After-EOF & Tail Recovery in Both Backends**:
    - `SoLoudPlayerBackend.appendQueueItem`: when `_isCompleted && !_isPaused && _activeHandle == null` and `appendedIdx == (_currentIndex ?? -1) + 1`, immediately call `_startIndex(appendedIdx, initialPositionMs: 0, autoPlay: true, gen: _queueGeneration)` instead of only preloading.
    - `JustAudioPlayerBackend`: avoid `just_audio_media_kit` (`mpv --keep-open=yes`) EOF stalls and local-WAV `_loadCompleter` hangs by calling `stop()` cleanly before reloading a queue in `setQueue` when a player session is already active, and in `appendQueueItem`, seeking to `(appendedIdx, 0)` and calling `play()` if `player.processingState == ProcessingState.completed` while not paused.
- **Rationale**: Fixes real-EPUB mid-chapter freezes after 2 segments observed on both `just_audio` and `SoLoud` caused by unbounded lookahead, warmup self-deadlock, silent `catch (_) {}`, and append-after-EOF races between `_drainReadyAppendsAndScheduleLookahead` and `_continueFromStalledTail`.

## Risks / Trade-offs

- **Temporary dual-package bundle size during A/B evaluation** (`libmpv` ~30-50 MB + `flutter_soloud` ~2-3 MB) -> Accepted during comparison phase; once a winning backend is chosen, the unused dependency can be removed from `pubspec.yaml` without altering `AudioPlayerBackend` callers.
- **Vietnamese tonal clarity under `signalsmith-stretch` (`1.25x-2.0x`)** -> Spectral time-stretching behaves differently from Sonic/WSOLA on tonal speech; exposing the runtime Settings toggle directly enables ear-testing against `just_audio` before committing for release.
- **Windows/Linux `libmpv` bundle size (~30-50 MB)** via `media_kit_libs_windows_audio` / `media_kit_libs_linux` -> Accepted trade-off for a single unified cross-platform player backend and zero Rust audio maintenance.
- **First-utterance cold-start TTFA increases from ~140 ms to ~500-900 ms** on cache miss -> Mitigated by `isBuffering` spinner feedback and immediate `N = 2` lookahead + next-chapter utterance `0` warmup so 99%+ of playback has `0 ms` transition delay.
- **Stale un-baked utterance caches from prior builds** -> Existing cached utterance WAVs lack baked trailing silence; differentiate them cleanly via a versioned cache signature suffix (e.g., `UtterancePackingConfig.signature` or cache version tag) so old silence-less fragments do not mix with baked-silence WAVs.
- **Double silence during chapter merge** -> Mitigated explicitly by passing `pauseMs: 0` for speakable utterances in `assembleChapterArchive` and verifying with unit tests in `wav_cache.rs` and `audio_cache_manager_test.dart`.
- **Windows CLI sandbox behavior** -> `flutter`, `dart`, and `frb_codegen` hang on `D:\tools\flutter\bin\cache\lockfile` inside the sandbox and MUST run with `BypassSandbox: true`; `cargo test` and `openspec` run sandboxed.

## Migration Plan

1. No Drift DB `schemaVersion` bump is required (`utterance_audio_cache` and `chapter_audio_archives` already exist at `schemaVersion = 2`).
2. Bump the cache packing/format signature (e.g., appending `-b2` or `v2` in `UtterancePackingConfig.signature` / cache key) so any pre-existing un-baked utterance WAVs are cleanly bypassed and re-synthesized with baked trailing silence, while existing `utterance_audio_cache` entries age out naturally via LRU or chapter archive cleanup.
3. Update `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/log.md` to reflect the pure-TTS `onas-core` + file-based Flutter player boundary.
