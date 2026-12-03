# Proposal

## Why

Having validated low-latency local streaming (`TTFA 79–125 ms`, `RTF 0.32–0.36`, `0 underruns`) in the Tauri 2 Windows PoC, we are migrating `onas-audio` to a **Flutter + `flutter_rust_bridge` v2 (Native Assets) + `crates/onas-core`** monorepo. This establishes the target cross-platform foundation for **Onas** (*Sách Nói*) so mobile background audio (`audio_service` / `just_audio`), reactive local DB (`drift`/SQLite), and EPUB parsing can live in Dart while keeping the stateless speech/audio engine in Rust (per `knowledge/architecture/monorepo-flutter-rust.md`).

## What Changes

- **Remove Tauri 2 PoC shell (**BREAKING** for the PoC desktop wrapper)**: Remove `src/`, `src-tauri/`, `package.json`, `pnpm-lock.yaml`, `pnpm-workspace.yaml`, `vite.config.ts`, `tsconfig.json`, and `index.html` (preserved in git commit `e0d450d`).
- **Create Cargo workspace & stateless Rust engine (`crates/onas-core`)**: Move and refactor `ffi.rs`, `g2p.rs`, `audio.rs`, and `engine.rs` from the PoC into `crates/onas-core` with `crate-type = ["staticlib", "cdylib", "rlib"]`, removing all `tauri` dependencies and exposing a `flutter_rust_bridge` v2 API (`api.rs`) with Dart `StreamSink`s for status and live telemetry.
- **Create Flutter app (`apps/onas_app`) with Native Assets (`hook/build.dart`)**:
  - Scaffold Flutter (`3.47.7` / Dart `3.13.5`) under `apps/onas_app` and integrate `flutter_rust_bridge` v2 (`2.13.0`) using `--integration-backend native-assets`.
  - Configure `apps/onas_app/hook/build.dart` to build `crates/onas-core` and bundle the prebuilt `audiocpp.dll` (`CodeAsset` with `DynamicLoadingBundled`) without compiling `audio.cpp` from source (per `knowledge/devops/cicd-native-assets.md`).
  - Build a clean, layered Flutter UI (`UI / Controller / Bridge Service`) matching the PoC verification surface (asset readiness check, thread selector, PR #234 short-sentence & paragraph presets, Speak/Stop, live TTFA/RTF/frame/underrun metrics), backed by `mockito` unit tests and `WidgetTester` widget tests.

## Capabilities

### New Capabilities

- `flutter-native-assets-bridge`: Compiles `crates/onas-core` and bundles prebuilt `libaudiocpp` via Dart Native Assets (`hook/build.dart`), exposing typed `flutter_rust_bridge` v2 async commands and status/metrics streams to Flutter.
- `flutter-streaming-ui`: Provides a layered, responsive Flutter interface for local asset validation, engine initialization, PR #234 preset & free-text streaming synthesis, and live telemetry display, testable with `mockito` and `WidgetTester`.

### Modified Capabilities

<!-- None: `audiocpp-stream-capi` (C ABI 0.5.0 in D:\projects\audio.cpp) and `local-tts-streaming` behavioral requirements remain unchanged; `crates/onas-core` continues to satisfy `local-tts-streaming`. -->

## Impact

- **OKF References**: `knowledge/index.md`, `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, `knowledge/devops/cicd-native-assets.md`.
- **C ABI Contract**: **Unchanged** — continues using `audio.cpp` C ABI `0.5.0` (`audiocpp_stream_set_event_callback`) and prebuilt `D:\projects\audio.cpp\build-vieneu\bin\audiocpp.dll` / `.lib`.
- **Scope Boundary (Phase 1)**: EPUB Isolate parser, `drift`/SQLite library persistence, and mobile `audio_service` background playback are deferred to Phase 2 once the Flutter + FRB v2 Native Assets streaming loop is verified on Windows.
