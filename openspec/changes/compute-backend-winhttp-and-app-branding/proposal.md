# Proposal

## Why

1. **Compute backend & thread control**: On Windows and Android devices where `vieneu_v3_turbo` Q8_0 runs slower on Vulkan than CPU, `crates/onas-core` currently forces GPU (`vulkan`/`metal`) first with CPU only as an error fallback, leaving users no way to select CPU. Meanwhile, `SynthesisScheduler` hard-codes `threads: 4` and `PocHomeBody` hard-codes `[1, 2, 4, 6, 8]` regardless of the device's actual CPU core count.
2. **Windows portable asset download SSL failure**: Windows portable builds hit SSL certificate verification errors (`HandshakeException: CERTIFICATE_VERIFY_FAILED`) when downloading `sea_g2p.bin` from GitHub Releases (`github.com` -> `release-assets.githubusercontent.com`) via `dart:io`'s bundled BoringSSL CA store (which does not consult Windows Schannel / Certificate Store), and `TtsAssetManager` lacks a `User-Agent` header, retry/backoff, Windows `.bin` rename-lock retry, and progress-notification throttling.
3. **Inconsistent app branding**: User-facing application titles across platforms still display lowercase `onas_app` (and Windows ships `onas_app.exe`) instead of `Onas Audio` and `OnasAudio.exe`.

## What Changes

- **Device-spec-aware Compute Backend & Thread Selection (Level 1 — no `audio.cpp` C ABI change)**:
  - Change the default TTS compute backend preference to **CPU**, and allow users to switch between `CPU` and platform GPU (`Vulkan (GPU)` on Windows/Linux/Android, `Metal (GPU)` on macOS/iOS) with safe automatic CPU fallback and a surfaced fallback reason if GPU initialization fails.
  - Detect logical CPU cores dynamically (`Platform.numberOfProcessors` / `std::thread::available_parallelism()`), recommend `clamp(logicalCores ~/ 2, 2, 8)`, replace fixed `[1, 2, 4, 6, 8]` options with dynamic `1..logicalCores` selection, and persist both `ttsComputeBackend` and `ttsThreads` in Drift `AppSettings`.
  - Wire persisted backend and thread preferences through `TtsController` and `SynthesisScheduler` (removing hard-coded `threads: 4`), support serialized hot-reinit (`reinitEngine`), and reset `EngineTelemetryTracker` whenever backend or thread count changes so stale `avgRTF` does not bias adaptive playback policy.
- **Windows Native WinHTTP Client & Downloader Hardening**:
  - Use `package:win_http` (`WinHttpClient.defaultConfiguration()`) as the default `http.Client` on Windows inside `TtsAssetManager` so downloads use native Windows Schannel TLS, Windows Certificate Store, AIA intermediate fetching, and system proxy settings, while keeping standard `http.Client` on non-Windows platforms and keeping `clientFactory` injectable for `MockClient` tests.
  - Harden `TtsAssetManager._downloadSingleEntry` with `User-Agent: onas-audio-asset-fetcher/1.0`, bounded retry with backoff + `Range` resume on transient network errors, bounded retry on Windows `partFile.rename` (`FileSystemException` AV/Defender scan locks), and throttled `notifyListeners()`.
- **Cross-Platform App Branding (`Onas Audio`) & Windows Executable (`OnasAudio.exe`)**:
  - Update user-visible display names to `Onas Audio` across Windows (`main.cpp`), Android (`AndroidManifest.xml`), iOS (`Info.plist`), macOS (`AppInfo.xcconfig`), Linux (`my_application.cc`), and Web (`index.html`, `manifest.json`).
  - Rename the Windows executable to `OnasAudio.exe` (`windows/CMakeLists.txt`, `windows/runner/Runner.rc` `InternalName`/`OriginalFilename`, `scripts/installer/onas_audio.iss`, `scripts/test_windows_smtc.ps1`) while preserving `CompanyName = com.onas`, `ProductName = Onas Audio`, package IDs (`com.onas.onas_app`), and Dart package name (`onas_app`) so existing user AppData/SQLite storage and upgrades remain intact.

## Capabilities

### New Capabilities
- `app-branding-and-identity`: Consistent `Onas Audio` display naming across all supported platforms and `OnasAudio.exe` Windows executable/installer alignment without breaking existing package IDs or storage paths.

### Modified Capabilities
- `local-tts-streaming`: Support explicit `ComputeBackendPreference` (`Cpu` default, `Gpu` with safe CPU fallback + `backend_fallback_reason` in `EngineStatus`) and clean re-initialization across backend/thread switches.
- `flutter-streaming-ui`: Expose persisted compute backend selector (`CPU` vs `Vulkan (GPU)`/`Metal (GPU)`), device-spec-aware dynamic CPU thread selector (`1..logicalCores`), hot-reinit with telemetry reset, and fallback vs explicit CPU status clarity in `VoicesEngineScreen` and `PocHomeBody`.
- `tts-asset-management`: Route default Windows asset downloads through native WinHTTP (`win_http`) and harden downloader reliability (`User-Agent`, retry + `Range` resume, Windows rename-lock retry, throttled progress updates).

## Impact

- **OKF References**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, `knowledge/design/ui-responsive-system.md`, and `knowledge/devops/cicd-native-assets.md`.
- **Architecture & C ABI Contracts**:
  - **Monorepo boundary preserved**: `crates/onas-core` remains a stateless 1x TTS/WAV engine; UI, Drift DB, and asset downloads stay in `apps/onas_app`.
  - **`audio.cpp` C ABI (`>= 0.5.0`) is UNCHANGED**: No edits to `third_party/audio.cpp` or `apps/onas_app/hook/build.dart`.
  - **FRB Dart–Rust API updates**: `init_engine` adds a compute backend preference parameter and `EngineStatus` adds `backend_fallback_reason`, updating `apps/onas_app/lib/src/rust/frb_generated.dart` and triggering Tier 1 Rust (`onas-core`) rebuild while reusing cached `audiocpp` C++ archives.
- **Dependencies & Packaging**: Adds `win_http` to `apps/onas_app/pubspec.yaml` (Windows native HTTP adapter); updates Windows binary name to `OnasAudio.exe` (picked up automatically by `.github/workflows/app-ci-release.yml` Release wildcard packaging and explicitly referenced by `scripts/installer/onas_audio.iss`).
