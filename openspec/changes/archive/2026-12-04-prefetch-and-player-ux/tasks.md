# Tasks

## 1. Two-Worker Rust Engine & Prefetch FRB API (`crates/onas-core`)

- [x] 1.1 Split `crates/onas-core/src/engine.rs` into dedicated `SynthWorker` (`LoadedSession` + `G2pFrontend`) and `PlaybackWorker` (`AudioPlayer` + `WsolaTimeStretcher`) threads with independent `playback_stop_flag` and `prefetch_stop_flag` cancellation, streaming PCM channel handoff for `speak_with_cache`, and `"synth_completed"` metrics emission; verify compilation and unit tests via `cargo test -p onas-core`.
- [x] 1.2 Expose `synthesize_to_wav(text, cache_wav_path)` and `cancel_prefetch()` in `crates/onas-core/src/api.rs`, add Rust unit tests covering prefetch cancellation/atomic `.tmp` cleanup without interrupting active playback, regenerate FRB bindings (`flutter_rust_bridge_codegen generate`, `BypassSandbox: true`), and verify with `cargo test -p onas-core` + `dart analyze` (`BypassSandbox: true`).

## 2. Lookahead Coordinator & Buffering State (`apps/onas_app`)

- [x] 2.1 Extend `SpeechEngineService` (`apps/onas_app/lib/services/speech_service.dart` + `dart run build_runner build` with `BypassSandbox: true`), update `ChapterPlaybackCoordinator` for `N = 2` lookahead prefetch + next-chapter utterance `0` warmup (skipped under `"Hết chương hiện tại"`), and add `isInitializingEngine`, `isBuffering`, `bufferedSecondsInChapter`, `hasPreviousChapter`, `hasNextChapter`, `previousChapter()`, `nextChapter()`, and `retryPlayback()` to `PlayerController`; verify with mocked unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` (`flutter test`, `BypassSandbox: true`).

## 3. Player Controls UX Upgrade & Accessibility (`apps/onas_app`)

- [x] 3.1 Upgrade `MiniPlayerBar` and `FullPlayerView` in `apps/onas_app/lib/widgets/player_sheets.dart` (hairline progress/buffer bar, cover artwork fallback, `-15s` quick rewind, buffering Play/Pause ring, debounced `onChangeEnd` scrubber with `secondaryTrackValue`, 5-button audiobook transport, 4-button Action Dock with Bottom Sheets + live sleep countdown badge, inline error banner with retry, and Reduced Motion support); verify with `WidgetTester` tests in `apps/onas_app/test/responsive_shell_test.dart` (`flutter test`, `BypassSandbox: true`) and fix all findings from a `flutter_a11y_agent` audit.

## 4. Full Verification

- [x] 4.1 Run `cargo test -p onas-core`, `dart analyze` (`BypassSandbox: true`), `flutter test` (`BypassSandbox: true`), and `openspec validate prefetch-and-player-ux --strict`, confirming zero errors across Rust, Dart analysis, unit/widget tests, and OpenSpec validation.
