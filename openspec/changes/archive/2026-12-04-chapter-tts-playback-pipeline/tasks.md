# Tasks

## 1. Pure-Rust WSOLA Speed & Tee-Streaming WAV Cache (`crates/onas-core`)

- [x] 1.1 Create `crates/onas-core/src/wsola.rs` implementing pitch-preserving WSOLA time-stretching (`0.8x–2.0x`) and wire speed control into `AudioPlayer`; verify duration scaling and boundary behavior with unit tests via `cargo test -p onas-core`.
- [x] 1.2 Create `crates/onas-core/src/wav_cache.rs` (atomic mono 16-bit 48 kHz `.tmp -> .wav` writer/reader with `startMs` seek and `merge_chapter_wav` with `pauseMs` silence) and expose `speak_with_cache`, `play_wav_file`, `set_playback_speed`, and `merge_chapter_wav` in `engine.rs` + `api.rs`; regenerate FRB bindings (`BypassSandbox: true`) and verify with `cargo test -p onas-core` + `dart analyze` (`BypassSandbox: true`).

## 2. Drift Audio Cache Schema & LRU Manager (`apps/onas_app`)

- [x] 2.1 Bump `OnasDatabase` `schemaVersion` to `2` adding `UtteranceAudioCache` and `ChapterAudioArchives` tables with `onUpgrade` migration, regenerate `onas_database.g.dart` (`BypassSandbox: true`), and create `apps/onas_app/lib/data/audio_cache_manager.dart` (cache lookup by `voice + packingSignature`, `500 MB` LRU eviction respecting `pinned`, book-delete disk cleanup, and chapter WAV merge trigger); verify with `NativeDatabase.memory()` unit tests in `apps/onas_app/test/audio_cache_manager_test.dart` (`flutter test`, `BypassSandbox: true`).

## 3. Chapter Playback Coordinator & Sleep Timer

- [x] 3.1 Extend `SpeechEngineService` (`apps/onas_app/lib/services/speech_service.dart` + regenerated `mockito` mocks) and implement `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart` wired into `PlayerController` (auto-init engine, sequential utterance + `PauseSegment` timer, cached WAV replay vs tee-streaming, `±15s` seek, `0.8x–2.0x` speed, auto chapter advance, and real countdown sleep timer including `"Hết chương hiện tại"`); verify with mocked unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` (`flutter test`, `BypassSandbox: true`).

## 4. Reader Auto-Scroll, Player UI & Full Verification

- [x] 4.1 Update `apps/onas_app/lib/screens/reader_screen.dart` (highlight active sentence range `[firstSentenceOrder..lastSentenceOrder]`, smart auto-scroll pausing on manual scroll + `"Quay lại câu đang phát"` floating button) and `apps/onas_app/lib/widgets/player_sheets.dart` (add `"Hết chương hiện tại"` sleep timer option + chapter cache pin button); verify with `WidgetTester` tests in `apps/onas_app/test/responsive_shell_test.dart` and `flutter_a11y_agent` audit.
- [x] 4.2 Run `cargo test -p onas-core`, `dart analyze` (`BypassSandbox: true`), `flutter test` (`BypassSandbox: true`), and `openspec validate chapter-tts-playback-pipeline --strict`, confirming all checks pass with zero errors.
