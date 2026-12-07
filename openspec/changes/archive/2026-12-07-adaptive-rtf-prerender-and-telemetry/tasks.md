# Tasks

## 1. Explicit Compute Backend Reporting (`onas-core` -> FRB -> Dart)

- [x] 1.1 Update `crates/onas-core/src/engine.rs` (`EngineStatus.active_backend`, platform GPU `"vulkan"`/`"metal"` probe before `"cpu"` fallback) and regenerate FRB bindings (`flutter_rust_bridge_codegen generate` or manual sync in `frb_generated.*` & `apps/onas_app/lib/src/rust/`). Verify with `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`).

## 2. Shared `EngineTelemetryTracker`, Weighted `avgRTF` & Policy Persistence

- [x] 2.1 Create `apps/onas_app/lib/services/engine_telemetry_tracker.dart` (`avgRtf`, `lastTtfaMs`, `sampleCount`, `recordSynthesis(synthMs, audioMs, ttfaMs)`, `reset()`) and wire it into `TtsController`, `ChapterPlaybackCoordinator`, and `AudiobookRepository` (`PlaybackSynthesisPolicy`: `auto`, `alwaysStream`, `alwaysPrerender` + persisted telemetry totals).
- [x] 2.2 Add unit tests for `EngineTelemetryTracker` and `AudiobookRepository` persistence; verify with `dart analyze` and `flutter test` (`BypassSandbox: true`).

## 3. Adaptive Streaming Policy & Multi-Chapter Pre-render Queue

- [x] 3.1 Update `ChapterPlaybackCoordinator` (`apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`) to adapt lookahead (`N = 2` for `avgRtf < 0.85`, `N = 4` for `0.85 <= avgRtf < 1.30`) and pre-render the chapter archive before starting playback when `avgRtf >= 1.30` (under `auto` or `alwaysPrerender`), and add `PreRenderQueueController` (`apps/onas_app/lib/controllers/prerender_queue_controller.dart`) for pauseable/resumable multi-chapter pre-rendering into pinned `chapter.wav` archives.
- [x] 3.2 Add unit tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` covering `0.85` / `1.30` adaptive thresholds, policy overrides, and multi-chapter queue pause/resume; verify with `flutter test test/chapter_playback_coordinator_test.dart` (`BypassSandbox: true`).

## 4. `VoicesEngineScreen`, `ReaderScreen` TOC & `FullPlayerView` UI + Full Verification

- [x] 4.1 Implement `_EngineTelemetryCard` & `_PreRenderQueueCard` in `apps/onas_app/lib/screens/voices_engine_screen.dart` (renaming title to `Engine & Cài đặt`), add per-sentence pre-render progress + non-blocking `avgRTF >= 1.30` banner in `FullPlayerView` / `ReaderScreen`, and add `"Chuẩn bị nghe offline"` + `offline_pin` icons in `ReaderScreen` Chapter TOC per `knowledge/design/ui-responsive-system.md` Section 5; run `flutter_a11y_agent` audit and update `apps/onas_app/test/responsive_shell_test.dart`.
- [x] 4.2 Run `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `dart analyze`, `flutter test`, `flutter build apk --debug --target-platform android-arm64`, and `flutter build windows --release` (`BypassSandbox: true`), and update `knowledge/log.md`.
