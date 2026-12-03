# Proposal

## Why

Currently, `crates/onas-core/src/engine.rs` runs both TTS inference and `cpal` audio playback on a single worker thread and blocks until the speaker ring buffer drains at the end of every utterance. Consequently, lookahead synthesis cannot overlap with active playback, causing audible TTFA gaps (~350–600ms+) between uncached utterances, and `apps/onas_app/lib/widgets/player_sheets.dart` lacks audiobook transport ergonomics (scrubber jitter on drag, missing chapter navigation & buffer track, raw `DropdownButton` controls, and missing buffering/cover feedback on `MiniPlayerBar`).

This change introduces a 2-worker lookahead prefetch pipeline (`SynthWorker` + `PlaybackWorker`) paired with an audiobook-grade audio control bar upgrade in one cohesive change. Reference documents consulted: `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, and `knowledge/design/ui-responsive-system.md`. Neither `audio.cpp` nor C ABI `>= 0.5.0` is modified.

## What Changes

- **2-Worker Lookahead Prefetch Engine (`crates/onas-core`)**:
  - Split the single worker in `crates/onas-core/src/engine.rs` into a `SynthWorker` (owning `LoadedSession` + `G2pFrontend`) and a `PlaybackWorker` (owning `AudioPlayer` + `WsolaTimeStretcher`) with independent `playback_stop_flag` and `prefetch_stop_flag`.
  - Add FRB-exposed APIs `synthesize_to_wav(text, cache_wav_path)` and `cancel_prefetch()` while keeping first-utterance `speak_with_cache` tee-streaming for low initial TTFA.
- **Lookahead Coordination & Reactive Buffering State (`apps/onas_app`)**:
  - Update `ChapterPlaybackCoordinator` to run `N = 2` utterance lookahead prefetch in the background via `synthesize_to_wav`, plus optional utterance `0` prefetch of the next chapter when the sleep timer is not set to `"Hết chương hiện tại"`.
  - Expose `isBuffering`, `isInitializingEngine`, and `bufferedSecondsInChapter` on `PlayerController`, and cancel in-flight prefetch independently on chapter switch or distant seek without clipping live playback when only prefetch is invalidated.
- **Audio Player Controls UI/UX Upgrade (`apps/onas_app/lib/widgets/player_sheets.dart`)**:
  - Upgrade `MiniPlayerBar` with a hairline playback + buffer progress bar, real EPUB cover artwork (`coverImagePath` with fallback), a `>= 48dp` `-15s` quick-rewind button, and a buffering indicator around Play/Pause.
  - Upgrade `FullPlayerView` with debounced scrubbing (`onChangeEnd` commit + `Slider.secondaryTrackValue` buffer track), a 5-button audiobook transport row (`Prev Chapter | -15s | Play/Pause 64dp | +15s | Next Chapter`), a 4-button Action Dock opening dedicated Bottom Sheets (Speed slider + chips, Voice picker, Sleep timer with live countdown badge, Offline pin/cache progress) replacing the 3 `DropdownButton`s, an inline error banner with retry, Reduced Motion support, and full WCAG 2.1 AA semantics.

## Capabilities

### New Capabilities
- `prefetch-tts-pipeline`: 2-worker Rust TTS/playback decoupling (`SynthWorker` + `PlaybackWorker`), independent cancellation, `N = 2` utterance lookahead prefetch (plus cross-chapter utterance-0 warmup), and reactive buffering/cache progress state.
- `audio-player-controls-ux`: Upgraded `MiniPlayerBar` and `FullPlayerView` audiobook transport controls, debounced buffered scrubber, 4-button Action Dock with Bottom Sheets, inline error recovery, and Reduced Motion / WCAG 2.1 AA compliance.

### Modified Capabilities
<!-- No existing requirement texts in openspec/specs/ are broken; this extends chapter playback and responsive shell baselines cleanly via new capabilities. -->

## Impact

- **Native Engine & Bridge**: `crates/onas-core/src/{engine.rs,api.rs,frb_generated.rs}` (`audio.cpp` and C ABI `0.5.0` remain untouched).
- **Flutter State & Playback**: `apps/onas_app/lib/services/speech_service.dart`, `apps/onas_app/lib/controllers/{chapter_playback_coordinator.dart,player_controller.dart}`, and generated `mockito` mocks.
- **Flutter UI & Tests**: `apps/onas_app/lib/widgets/player_sheets.dart` (plus any extracted Bottom Sheet widgets), `apps/onas_app/test/{chapter_playback_coordinator_test.dart,responsive_shell_test.dart}`.
