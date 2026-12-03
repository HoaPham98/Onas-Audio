# Tasks

## 1. Monorepo Cleanup & `crates/onas-core` Extraction

- [x] 1.1 Remove the Tauri 2 PoC shell (`src/`, `src-tauri/`, `dist/`, `node_modules/`, `package.json`, `pnpm-lock.yaml`, `pnpm-workspace.yaml`, `tsconfig.json`, `vite.config.ts`, `index.html`) and update `.gitignore` for Flutter (`apps/onas_app/.dart_tool/`, `apps/onas_app/build/`, `target/`, `assets/vieneu/models/`, `assets/vieneu/g2p/`); verify `git status` shows only expected removals and `.gitignore` updates
- [x] 1.2 Create root `Cargo.toml` workspace (`members = ["crates/onas-core"]`) and `crates/onas-core/` (`Cargo.toml` with `crate-type = ["staticlib", "cdylib", "rlib"]`, `flutter_rust_bridge = "=2.13.0"`, `cpal`, `ringbuf`, `sea-g2p-rs`, `serde`; `build.rs` linking `audiocpp.lib` from `AUDIOCPP_BIN_DIR`)
- [x] 1.3 Port `ffi.rs`, `g2p.rs`, `audio.rs`, and `engine.rs` into `crates/onas-core/src/`, replacing `tauri::AppHandle` event emission with `flutter_rust_bridge` `StreamSink`s and exposing `src/api.rs` (`default_asset_root`, `check_assets`, `init_engine`, `speak`, `stop`, `get_status`, `subscribe_status`, `subscribe_metrics`); verify `cargo check -p onas-core` and `cargo test -p onas-core` pass with zero warnings

## 2. Flutter App & FRB v2 Native Assets Setup

- [x] 2.1 Create `apps/onas_app` with `flutter create` (using `BypassSandbox: true`), configure `pubspec.yaml` (`flutter_rust_bridge`, `flutter_rust_bridge_hooks`, `mockito`, `build_runner`, `test`), and run `flutter_rust_bridge_codegen generate` targeting `crates/onas-core` and `apps/onas_app/lib/src/rust` with `--integration-backend native-assets` (or equivalent Native Assets hook setup); verify `dart analyze` passes on the generated bridge
- [x] 2.2 Configure `apps/onas_app/hook/build.dart` to compile `crates/onas-core` and bundle prebuilt `audiocpp.dll` as a `CodeAsset` (`DynamicLoadingBundled`) from `AUDIOCPP_BIN_DIR` (default `D:\projects\audio.cpp\build-vieneu\bin`); verify `flutter build windows` (with `BypassSandbox: true`) succeeds and places `onas_core.dll` and `audiocpp.dll` in the Windows runner output directory

## 3. Layered Flutter UI & Automated Tests

- [x] 3.1 Implement `SpeechEngineService` abstraction (`lib/services/speech_service.dart`, `FrbSpeechEngineService`) and `TtsController` (`lib/controllers/tts_controller.dart`) managing asset readiness, initialization, presets (PR #234 short sentences + long paragraph), Speak/Stop state, and telemetry; add unit tests (`test/tts_controller_test.dart`) using generated `mockito` mocks (`dart run build_runner build` + `flutter test`)
- [x] 3.2 Implement responsive `PocHomeScreen` (`lib/screens/poc_home_screen.dart`) using `LayoutBuilder` for asset verification, thread selector, PR #234 presets, Speak/Stop controls, and live telemetry cards (`TTFA`, `Frames`, `Duration`, `Elapsed`, `RTF`, `Underruns`, phoneme preview, run log); add widget tests (`test/poc_home_screen_test.dart`) using `WidgetTester` + `mockito` and verify `dart analyze` and `flutter test` pass cleanly

## 4. Windows End-to-End Verification & OKF Update

- [x] 4.1 Run `apps/onas_app` on Windows (`flutter run -d windows` or built `onas_app.exe` with `BypassSandbox: true`), initialize `vieneu-v3-turbo-q8_0.gguf` + Ngọc Huyền (PR #234), verify audible streaming on `"Hành lý."` (no repetition) and the multi-sentence paragraph, and verify `Stop` silences playback immediately
- [x] 4.2 Record verified Flutter Windows benchmarks in `knowledge/log.md` and run final `cargo test -p onas-core`, `dart analyze`, and `flutter test` checks
