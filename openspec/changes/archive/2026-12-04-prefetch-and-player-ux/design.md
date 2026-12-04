# Design

## Context

See [proposal.md](file:///d:/projects/onas-audio/openspec/changes/prefetch-and-player-ux/proposal.md) for motivation. After `chapter-tts-playback-pipeline`, `crates/onas-core/src/engine.rs` runs TTS inference and `cpal` draining sequentially on one worker thread, and `apps/onas_app/lib/widgets/player_sheets.dart` exposes raw `DropdownButton` controls with direct-commit `Slider.onChanged` seeks.

Constraints (per `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`):
- `crates/onas-core` remains stateless (no SQLite/EPUB parsing in Rust).
- `audio.cpp` and C ABI `>= 0.5.0` remain unmodified, and `hook/build.dart` continues linking prebuilt binaries rather than compiling C++ from source.

## Goals / Non-Goals

**Goals:**
- Overlap TTS inference (`SynthWorker`) with `AudioPlayer` playback (`PlaybackWorker`) so lookahead utterances are ready as WAV files before the active utterance finishes playing.
- Provide independent cancellation for prefetch (`prefetch_stop_flag`) vs playback (`playback_stop_flag`).
- Upgrade `MiniPlayerBar` and `FullPlayerView` with debounced scrubbing, buffered track visualization, 5-button audiobook transport, and a 4-button Action Dock with Bottom Sheets.

**Non-Goals:**
- Cross-utterance continuous ring-buffer stitching inside Rust (deferred because per-utterance WAV boundaries + Dart coordinator keep WSOLA mid-utterance speed changes and `[firstSentenceOrder..lastSentenceOrder]` highlighting exact).
- System background audio service / CarPlay / Android Auto native media-session plugins (out of scope for this change).

## Decisions

### 1. Two-Worker Rust Engine Architecture (`SynthWorker` + `PlaybackWorker`)

```text
  Flutter / FRB
    |-- init_engine / speak_with_cache / synthesize_to_wav / cancel_prefetch
    |       v
    |   +------------------------------------------+
    |   | SynthWorker Thread                       |
    |   | - Owns LoadedSession + G2pFrontend       |
    |   | - prefetch_stop_flag / synth_stop_flag   |
    |   | - Tee-streams PCM via mpsc -> Playback   |
    |   |   OR writes cache WAV silently           |
    |   +------------------------------------------+
    |       | (PCM chunks for tee-stream)
    |       v
    |   +------------------------------------------+
    |   | PlaybackWorker Thread                    |
    |   | - Owns AudioPlayer + WsolaTimeStretcher  |
    |   | - Plays PCM stream or PlayWavFile(path)  |
    |   | - playback_stop_flag + StopHandle        |
    |   +------------------------------------------+
    |
    |-- play_wav_file / set_playback_speed / stop  --> PlaybackWorker
```

- **Rationale over single-worker queuing**: In `audio.cpp`, a single `LoadedSession` processes one request at a time, whereas `AudioPlayer` spends ~65–75% of wall time just draining the `cpal` ring buffer (`RTF ~0.25–0.35`). Moving `AudioPlayer` + `wait_until_drained` to `PlaybackWorker` frees `SynthWorker` as soon as the last frame of utterance `i` is generated.
- **Channel handoff for Tee-Streaming (`speak_with_cache`)**:
  - `SynthWorker` creates a bounded or `mpsc::channel<PcmChunk>` and sends `PlaybackCmd::PlayPcmStream { rx, reply }` to `PlaybackWorker`, then runs `audiocpp_stream_start` pushing `Vec<f32>` frames into both `AtomicWavWriter` and `tx`.
  - When inference ends cleanly and `.tmp -> .wav` renames atomically, `speak_with_cache` returns `WavCacheInfo` immediately so Dart can kick off `synthesize_to_wav` for lookahead utterances while `PlaybackWorker` finishes playing utterance `i`.
  - Synchronization: `ChapterPlaybackCoordinator` knows when `PlaybackWorker` finishes playing utterance `i` because `speak_with_cache` (or a companion `awaitPlaybackDrain` / completion future) resolves playback separately from synthesis! Specifically, exposing `speak_with_cache` to return once synthesis completes + exposing `await_playback_idle()` (or keeping `speak_with_cache` returning synthesis result while `play_pcm_or_wait` tracks `PlaybackWorker` drain) ensures `ChapterPlaybackCoordinator` knows both: (a) when TTS is free to prefetch `U_{i+1}`, and (b) when `AudioPlayer` finished playing `U_i` so highlight advances accurately to `U_{i+1}`!
  - Simpler alternative adopted here: `synthesize_to_wav(text, wav_path)` runs exclusively on `SynthWorker` (never touches `PlaybackWorker`), while `speak_with_cache(text, wav_path)` waits for `PlaybackWorker` drain before returning? **Wait**: if `speak_with_cache` blocked on `PlaybackWorker` drain, Dart couldn't schedule `synthesize_to_wav` while `U_0` is still playing! Therefore:
    - Option 1: Dart calls `await speak_with_cache(text, wavPath)` (returns `WavCacheInfo` once `U_0` finishes playing? No — then `U_1` wouldn't start prefetching until `U_0` ends).
    - Option 2 (Chosen): `speak_with_cache` returns a `Future` when `PlaybackWorker` finishes draining `U_0` (preserving exact existing highlight timing), AND emitting a `"synth_done"` event on `subscribeMetrics()` (already exists: `phase: "synth_completed"` before drain!) **OR** having Rust auto-return `synthesize_to_wav` concurrently because `SynthWorker` is free as soon as `"synth_completed"` arrives on `subscribeMetrics()`!
    - Let's verify how clean that is: `on_stream_event` + `run_speak` emits `StreamingMetricsEvent { phase: "synth_completed", ... }` right after `audiocpp_stream_finish` frees `SynthWorker`, while `speak_with_cache` still awaits `PlaybackWorker` drain so callers don't advance highlight early. On seeing `phase == "synth_completed"` (or when calling `play_wav_file`), `ChapterPlaybackCoordinator` immediately fires `unawaited(_scheduleLookahead(i + 1, count: 2))` onto `SynthWorker`! Zero breaking change to `speak_with_cache` highlight semantics, and true overlap!

### 2. Coordinator Lookahead Window (`N = 2`) & Next-Chapter Warmup

- In `ChapterPlaybackCoordinator`:
  - Maintains `_prefetchGeneration` (`int`) incremented on chapter change, voice/speed-reset? (speed doesn't invalidate WAV cache!), seek, or `stop()`.
  - Maintains an in-flight queue/set of `(utteranceId, Future)` capped to lookahead window `[currentIdx + 1 .. min(currentIdx + 2, utterances.length - 1)]`.
  - Skips any utterance that is `!isSpeakable` (`PauseSegment`) or already cached via `AudioCacheManager.lookupUtteranceCache`.
  - Calls `speechService.cancelPrefetch()` before restarting from a new index on seek/chapter switch.
  - When `currentIdx >= utterances.length - 2` and `shouldPrefetchNextChapter()` is `true` (false when `sleepTimerMinutes == kSleepTimerEndOfChapter`), resolves next chapter's first speakable utterance via `repository.loadOrRepackUtterances(nextChapterId)` and queues `synthesize_to_wav`.

### 3. `PlayerController` Reactive Playback/Buffer Telemetry

Add getters & listeners on `PlayerController`:
- `bool isInitializingEngine`
- `bool isBuffering` (true between Play tap / uncached utterance dispatch and first audio frame / WAV playback start)
- `int bufferedSecondsInChapter` (sum of cached/prefetched utterance durations ahead of or within active chapter)
- `double? chapterCacheRatio` (`cachedSpeakableCount / totalSpeakableCount`, optional subtitle on Offline Action Dock tile)
- `bool hasPreviousChapter`, `bool hasNextChapter` + `previousChapter()`, `nextChapter()`, `retryPlayback()`

### 4. `player_sheets.dart` Component Structure & UX Patterns

- **`MiniPlayerBar`**:
  - Thin `LinearProgressIndicator` / custom dual-track hairline (`2.5dp`) at the top edge showing `position / duration` and `buffered / duration`.
  - `_BookCoverThumb` using `Image.file(File(book.coverImagePath!))` with `errorBuilder` fallback to colored badge.
  - `-15s` `IconButton` (`minWidth: 48, minHeight: 48`, semantic label `'Tua lùi 15 giây'`) before the Play/Pause button.
  - `CircularProgressIndicator` ring around Play/Pause when `isInitializingEngine || isBuffering` (respecting `MediaQuery.disableAnimationsOf(context)`).
- **`FullPlayerView`**:
  - Inline error card (`Material` with `errorContainer` / accessible high contrast + `"Thử lại"` `TextButton.icon`) when `controller.playbackError != null`.
  - `StatefulBuilder` / stateful scrubber wrapper tracking `double? _dragSeconds` so `onChanged` updates preview text smoothly and `onChangeEnd` calls `controller.seekBySeconds(...)`, with `secondaryTrackValue` bound to `bufferedSecondsInChapter`.
  - 5-button transport row: `skip_previous_rounded` (Prev Chapter), `replay_10` / custom `"15"` rewind badge icon (`Icons.replay_rounded` or `Stack` `15` badge), `64dp` circular Play/Pause `FilledButton` with optional buffering ring, `forward` `"15"` icon, `skip_next_rounded` (Next Chapter). All buttons `>= 48x48dp` with `>= 8dp` spacing.
  - 4-button Action Dock (`Row`/`Wrap` of `_ActionDockTile`s with `>= 48x48dp` hit areas):
    1. **Tốc độ** (`${speed}x`) -> opens modal Bottom Sheet with preset `ChoiceChip`s (`0.8x..2.0x`) + fine `Slider` (`divisions: 24`, step `0.05x`).
    2. **Giọng đọc** (voice short label) -> opens modal Bottom Sheet listing `kOnasVoicePresets`.
    3. **Hẹn giờ** (live `MM:SS` countdown badge when active, or `'Hết chương'`, or `'Hẹn giờ'`) -> opens modal Bottom Sheet (`Không hẹn`, `15 phút`, `30 phút`, `60 phút`, `Hết chương hiện tại`).
    4. **Offline** (`Đã ghim` / `Ghim chương` + optional `%` cached) -> toggles `toggleChapterPinned()` (or opens cache status sheet showing chapter WAV status).

## Risks / Trade-offs

- **Two-thread `LoadedSession` safety (`audio.cpp`)**: `LoadedSession` is NEVER shared between threads — only `SynthWorker` ever touches `LoadedSession`, `G2pFrontend`, and `ffi::audiocpp_*`. `PlaybackWorker` touches only `AudioPlayer` and WAV file I/O. Therefore zero mutex contention or FFI thread-safety issues are introduced.
- **Lookahead vs Thermal/Battery**: Limiting lookahead to `N = 2` utterances bounds background TTS CPU work to a few seconds ahead of the listener and stops immediately via `cancel_prefetch()` on pause, seek, or chapter switch.
- **Widget Complexity**: Keeping `_ScrubberSection`, `_TransportRow`, and `_ActionDock` + bottom sheet helpers cleanly separated inside `player_sheets.dart` (or a dedicated `player_action_sheets.dart` if size grows) maintains readability and testability.
