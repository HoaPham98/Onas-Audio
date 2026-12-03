# Design

## Context

See `proposal.md` for motivation and scope, and `knowledge/index.md` for the authoritative OKF architecture and engine notes.
- Existing `D:\projects\onas-audio` holds the Tauri 2 PoC (`src/`, `src-tauri/`), assets (`assets/vieneu/`), and OKF docs (`knowledge/`).
- Installed toolchain: Flutter `3.47.7` (stable), Dart `3.13.5`, `flutter_rust_bridge_codegen` `2.13.0`, and prebuilt `D:\projects\audio.cpp\build-vieneu\bin\audiocpp.{dll,lib}` (C ABI `0.5.0`).

## Goals / Non-Goals

**Goals:**
- Cleanly remove the Tauri 2 PoC shell and replace it with a Cargo workspace (`crates/onas-core`) + Flutter app (`apps/onas_app`) monorepo.
- Wire `flutter_rust_bridge` v2 (`--integration-backend native-assets`) via `apps/onas_app/hook/build.dart` so `onas_core` and prebuilt `audiocpp.dll` bundle automatically for Windows without compiling `audio.cpp` from source.
- Structure `apps/onas_app` in layers (Service -> Controller -> Responsive UI) so unit and widget tests run fast with `mockito` without touching native assets or audio hardware.

**Non-Goals:**
- EPUB Isolate parser, `drift`/SQLite library DB, and mobile `audio_service`/`just_audio` integration (deferred to Phase 2).
- Android NDK / iOS Xcode CI matrix builds (deferred until Windows Flutter Native Assets streaming is verified).

## Architecture

```text
apps/onas_app (Flutter 3.47.7 / Dart 3.13.5)
  ├── lib/services/speech_service.dart   <-- Abstract interface (mocked with mockito in tests)
  ├── lib/controllers/tts_controller.dart <-- ChangeNotifier / state & preset logic
  ├── lib/screens/poc_home_screen.dart   <-- Responsive LayoutBuilder UI
  ├── lib/src/rust/                      <-- FRB v2 generated bindings
  └── hook/build.dart                      <-- Compiles crates/onas-core + bundles audiocpp.dll
          |
          | FRB v2 FFI + Dart StreamSink
          v
crates/onas-core (Pure Rust, crate-type = ["staticlib", "cdylib", "rlib"])
  ├── src/api.rs     <-- FRB entry points (check_assets, init_engine, speak, stop, streams)
  ├── src/engine.rs  <-- Single dedicated worker thread + audiocpp warm session
  ├── src/g2p.rs     <-- sea-g2p-rs crate (sea_g2p.bin)
  ├── src/audio.rs   <-- cpal + lock-free ringbuf + StopHandle
  ├── src/ffi.rs     <-- C ABI bindings to audiocpp.h (ABI >= 0.5.0)
  └── build.rs       <-- Links audiocpp.lib from AUDIOCPP_BIN_DIR
```

## Decisions

### 1. Prebuilt `audiocpp.dll` bundled via `CodeAsset` in `hook/build.dart`
- **Decision**: Do NOT invoke CMake inside `hook/build.dart` or `crates/onas-core/build.rs`. `crates/onas-core/build.rs` links `audiocpp.lib` from `AUDIOCPP_BIN_DIR` (default `D:\projects\audio.cpp\build-vieneu\bin`), and `apps/onas_app/hook/build.dart` registers `audiocpp.dll` as a `CodeAsset` with `DynamicLoadingBundled` alongside `FlutterRustBridgeNativeAssetsBuilder`.
- **Rationale**: Compiling `audio.cpp` + `ggml` inside Dart build hooks is slow and brittle; bundling the prebuilt DLL ensures `onas_core.dll` finds `audiocpp.dll` in the same Native Assets output directory on Windows (`flutter run`, `flutter build windows`).
- **Alternatives considered**: Copying `audiocpp.dll` via CMake `POST_BUILD` in `apps/onas_app/windows/CMakeLists.txt`. Rejected because Native Assets keeps bundling unified across platforms in `hook/build.dart`.

### 2. Stateless `onas-core` with FRB `StreamSink`
- **Decision**: Replace Tauri `AppHandle::emit` in `engine.rs` with two optional `StreamSink` slots (`status_stream` and `metrics_stream` via `frb_generated` / `StreamSink<T>`), keeping `EngineManager` in a global `OnceLock<EngineManager>`.
- **Rationale**: Allows Flutter to subscribe once on startup and receive live 80 ms frame telemetry (`ttfaMs`, `frames`, `audioDurationS`, `elapsedS`, `rtf`, `underruns`) without polling.

### 3. Layered Flutter Architecture & `mockito` Testing
- **Decision**: Wrap the generated FRB functions behind an abstract `SpeechEngineService` interface (`FrbSpeechEngineService` for runtime, `@GenerateMocks([SpeechEngineService])` for `test/`).
- **Rationale**: Keeps `dart analyze` and `flutter test` fast and deterministic without needing a 179 MB GGUF model or audio output device in unit/widget tests.

## Risks / Trade-offs

- **Sandbox hang on `flutter` / `dart` CLI on Windows** -> **Mitigation**: Always execute `flutter` and `dart` commands with `BypassSandbox: true` in agent sessions (documented in `openspec/config.yaml` and `knowledge/devops/cicd-native-assets.md`).
- **FRB `StreamSink` lifecycle across hot-restart** -> **Mitigation**: Re-registering `subscribeStatus` / `subscribeMetrics` replaces the previous sink cleanly in `EngineManager`, and `getStatus()` returns the current snapshot immediately on UI attach.
- **Native Assets `hook/build.dart` API differences across Dart 3.13 / `flutter_rust_bridge_hooks`** -> **Mitigation**: Inspect the generated `hook/build.dart` from `flutter_rust_bridge_codegen create/integrate --integration-backend native-assets` before adding the `audiocpp.dll` `CodeAsset`.
