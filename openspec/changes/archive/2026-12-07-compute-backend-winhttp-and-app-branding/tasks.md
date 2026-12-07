# Tasks

## 1. Rust `onas-core` Compute Backend Selection & FRB Bindings

- [x] 1.1 Add `ComputeBackendPreference` (`Cpu`, `Gpu`), `EngineStatus.backend_fallback_reason: Option<String>`, and `create_session_for_preference` in `crates/onas-core/src/engine.rs` (defaulting `Cpu` directly to `"cpu"` and falling back `Gpu` -> `"cpu"` with reason on GPU failure); update `init_engine` in `crates/onas-core/src/api.rs` and verify with `cargo test --manifest-path crates/onas-core/Cargo.toml` covering `Cpu`, `Gpu`, and fallback unit tests.
- [x] 1.2 Regenerate `flutter_rust_bridge` v2 Dart/Rust bindings (`flutter_rust_bridge_codegen generate` from `apps/onas_app`) and verify `dart analyze` (`BypassSandbox: true`) passes with zero errors on generated `lib/src/rust/*.dart`.

## 2. Device Compute Specs, Drift Persistence & Serialized Hot-Reinit

- [x] 2.1 Add `DeviceComputeSpecs` helper (`logicalCores`, `recommendedThreads = clamp(logicalCores ~/ 2, 2, 8)`, platform GPU label) and add persisted `ttsComputeBackend` (`cpu` default | `gpu`) and `ttsThreads` fields in `PersistedAppSettings` / `AudiobookRepository` (`apps/onas_app/lib/data/audiobook_repository.dart`) with unit tests in `test/audiobook_repository_test.dart`; verify via `flutter test test/audiobook_repository_test.dart` (`BypassSandbox: true`).
- [x] 2.2 Update `SpeechEngineService`, `FrbSpeechEngineService`, and regenerate `mockito` mocks (`test/tts_controller_test.mocks.dart` via `dart run build_runner build --delete-conflicting-outputs`, `BypassSandbox: true`) to pass `ComputeBackendPreference`; verify `dart analyze`.
- [x] 2.3 Update `SynthesisScheduler` (`apps/onas_app/lib/services/synthesis_scheduler.dart`) to remove hard-coded `threads: 4`, accept dynamic backend/thread providers, and implement serialized `reinitEngine`, and wire `TtsController` (`apps/onas_app/lib/controllers/tts_controller.dart`) + `main.dart` persistence callbacks and automatic `EngineTelemetryTracker.reset()` on backend/thread changes; verify with unit tests in `test/synthesis_scheduler_test.dart`, `test/tts_controller_test.dart`, and `test/chapter_playback_coordinator_test.dart` (`flutter test`, `BypassSandbox: true`).

## 3. Engine & Settings UI + Accessibility

- [x] 3.1 Update `VoicesEngineScreen` (`_EngineTelemetryCard` in `apps/onas_app/lib/screens/voices_engine_screen.dart`) to expose a `CPU` vs `Vulkan (GPU)` / `Metal (GPU)` selector, a dynamic `1..logicalCores` thread `Slider` with `Khuyến nghị: K / N luồng` guidance, and clear distinction between explicit `CPU` selection and GPU fallback (`backendFallbackReason`), and sync `PocHomeBody` (`apps/onas_app/lib/screens/poc_home_screen.dart`) to use dynamic device-spec thread options instead of `[1, 2, 4, 6, 8]`; verify with widget tests in `test/responsive_shell_test.dart` and `test/poc_home_screen_test.dart` at `375dp` and `2.0x` text scale (`flutter test`, `BypassSandbox: true`).
- [x] 3.2 Run `flutter_a11y_agent` accessibility audit on updated `VoicesEngineScreen` and `PocHomeBody` controls, resolve any High/Medium findings, and re-verify `dart analyze` and `flutter test` (`BypassSandbox: true`).

## 4. Windows `win_http` Integration & `TtsAssetManager` Hardening

- [x] 4.1 Add `win_http: ^0.2.3` to `apps/onas_app/pubspec.yaml`, run `flutter pub get` (`BypassSandbox: true`), and wire a platform HTTP client factory in `apps/onas_app/lib/services/tts_asset_manager.dart` returning `WinHttpClient.defaultConfiguration()` on Windows and `http.Client()` elsewhere (keeping `clientFactory` injectable for tests); verify `dart analyze` (`BypassSandbox: true`).
- [x] 4.2 Harden `TtsAssetManager._downloadSingleEntry` with `User-Agent: onas-audio-asset-fetcher/1.0`, bounded network retry with backoff + HTTP `Range` resume, bounded Windows `.part -> target` rename-lock retry, and throttled `notifyListeners()`; add unit tests in `test/tts_asset_manager_test.dart` covering retries, rename recovery, and Windows client selection, and verify with `flutter test test/tts_asset_manager_test.dart` (`BypassSandbox: true`).

## 5. Cross-Platform App Branding (`Onas Audio`) & `OnasAudio.exe`

- [x] 5.1 Update display names to `Onas Audio` in `apps/onas_app/windows/runner/main.cpp`, `apps/onas_app/android/app/src/main/AndroidManifest.xml`, `apps/onas_app/ios/Runner/Info.plist`, `apps/onas_app/macos/Runner/Configs/AppInfo.xcconfig`, `apps/onas_app/linux/runner/my_application.cc`, `apps/onas_app/web/index.html`, and `apps/onas_app/web/manifest.json` while keeping `com.onas.onas_app` identifiers unchanged.
- [x] 5.2 Rename the Windows executable target to `OnasAudio` (`OnasAudio.exe`) in `apps/onas_app/windows/CMakeLists.txt`, `apps/onas_app/windows/runner/Runner.rc` (`InternalName`/`OriginalFilename`), `scripts/installer/onas_audio.iss`, and `scripts/test_windows_smtc.ps1`, and verify `flutter build windows --release` (`BypassSandbox: true`) emits `apps/onas_app/build/windows/x64/runner/Release/OnasAudio.exe`.

## 6. Full Integration Verification & Knowledge Log

- [x] 6.1 Run full verification across the monorepo: `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze` (`BypassSandbox: true`), `flutter test` (`BypassSandbox: true`), and `python scripts/native_hash.py --json`; verify all suites pass without skipped assertions.
- [x] 6.2 Record verified outcomes and decisions in `knowledge/log.md`.

## Workflow follow-up

- Archive the change once implementation and review checks are complete.
