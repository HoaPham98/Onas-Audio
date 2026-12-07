# Design

## Context

See `proposal.md` (`Why`).

- `third_party/audio.cpp` C ABI (`>= 0.5.0`) already accepts `"cpu"`, `"vulkan"`, `"metal"`, and `"best"` via `audiocpp_backend_config.backend`, while `crates/onas-core/src/engine.rs` currently hard-codes GPU-first (`PREFERRED_GPU_BACKEND`) with CPU only on error fallback.
- `apps/onas_app/lib/services/synthesis_scheduler.dart` hard-codes `threads: 4` and caches `_engineKnownReady`, preventing dynamic thread selection or runtime backend switching.
- `apps/onas_app/lib/services/tts_asset_manager.dart` constructs `http.Client.new` (`IOClient` over `dart:io` BoringSSL static roots), which fails certificate verification on Windows portable builds behind proxies, antivirus TLS inspection, or GitHub Releases redirects when intermediate/root CAs depend on the Windows Certificate Store.
- Platform manifests and runner configurations still carry the template name `onas_app` (`onas_app.exe` on Windows).
- Aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md` (strictly no C/C++ compilation inside `apps/onas_app/hook/build.dart` and no edits to `third_party/audio.cpp`).

## Goals / Non-Goals

**Goals:**
- Default the TTS compute backend to `CPU` and let users toggle between `CPU` and platform GPU (`Vulkan (GPU)` / `Metal (GPU)`) with safe fallback to `CPU` and surfaced fallback diagnostics.
- Compute dynamic thread options from device logical CPU cores (`1..logicalCores`, recommended default `clamp(logicalCores ~/ 2, 2, 8)`), persist both backend and thread count in Drift `AppSettings`, and support serialized hot-reinit (`SynthesisScheduler.reinitEngine`) with automatic `EngineTelemetryTracker` reset.
- Fix Windows SSL/TLS download failures for `sea_g2p.bin` (and all TTS assets) by using `package:win_http` (`WinHttpClient.defaultConfiguration()`) on Windows alongside downloader retry, `Range` resume, Windows `.bin` rename-lock retry, and throttled progress notifications.
- Standardize display branding to `Onas Audio` across all platforms and rename the Windows executable to `OnasAudio.exe` while preserving bundle IDs and AppData paths.

**Non-Goals:**
- Modifying `third_party/audio.cpp` or expanding its C ABI to enumerate multi-GPU device indices (Level 2 device enumeration is deferred).
- Disabling TLS certificate verification (`badCertificateCallback => true`), which is rejected for security.
- Bundling `~240 MB` TTS assets inside installers or portable zips.
- Changing package/application IDs (`com.onas.onas_app`) or Dart package name (`onas_app`).

## Decisions

### 1. Rust `onas-core` Compute Backend Preference & Fallback Diagnostics
- **Decision**: Introduce `ComputeBackendPreference` (`Cpu`, `Gpu`) in `crates/onas-core/src/engine.rs` (re-exported in `api.rs`), add `pub backend_fallback_reason: Option<String>` to `EngineStatus`, and change `init_engine(asset_root: String, threads: i32, backend: ComputeBackendPreference)` to route through `create_session_for_preference(pref, try_backend)`:
  - `ComputeBackendPreference::Cpu` invokes `try_backend("cpu")` directly and sets `backend_fallback_reason = None`.
  - `ComputeBackendPreference::Gpu` invokes `try_backend(PREFERRED_GPU_BACKEND)` (`"metal"` on macOS/iOS, `"vulkan"` elsewhere); if GPU initialization fails, it falls back to `try_backend("cpu")` and populates `backend_fallback_reason = Some(gpu_err)`.
  - Re-initialization safety: `SynthCmd::Init` already sets `*loaded = None` before creating a new `LoadedSession` on the dedicated single worker thread, freeing the prior session/model cleanly.
- **Alternatives considered**: Enumerating individual Vulkan/Metal devices via new `audio.cpp` C ABI functions (Level 2). Deferred so `third_party/audio.cpp` and Tier 1 C++ caches remain untouched for this fix.

### 2. Device-Spec-Aware Threads, Drift Persistence & Serialized Hot-Reinit
- **Decision**:
  - Add a pure-Dart `DeviceComputeSpecs` helper (`logicalCores = Platform.numberOfProcessors.clamp(1, 128)`, `recommendedThreads = (logicalCores ~/ 2).clamp(2, 8).clamp(1, logicalCores)`, `platformGpuLabel = Platform.isMacOS || Platform.isIOS ? 'Metal (GPU)' : 'Vulkan (GPU)'`), injectable in constructors for deterministic widget/unit tests.
  - Persist `ttsComputeBackend` (`'cpu'` default | `'gpu'`) and `ttsThreads` (`int`, defaulting to `recommendedThreads` clamped to `1..logicalCores`) in Drift `AppSettings` (`AudiobookRepository` + `PersistedAppSettings`).
  - Update `SynthesisScheduler`: remove hard-coded `threads: 4`, accept dynamic backend/thread providers (or explicit params on `ensureEngineReady`), and add `reinitEngine(...)` which clears `_engineKnownReady`, cancels active low-priority synthesis if any, enqueues `_InitJob` on the serialized pump, updates `EngineStatus`/`activeBackend`, and completes safely before new synthesis runs.
  - Update `TtsController`: own `computeBackendPreference` and `threads`, persist changes via callbacks to `AudiobookRepository`, reset `EngineTelemetryTracker` on any backend or thread change (preventing stale `avgRTF` from skewing `auto` policy), and call `reinitEngine` when the engine is already initialized (or ready).
  - Update `VoicesEngineScreen` (`_EngineTelemetryCard`) and `PocHomeBody`: expose `SegmentedButton<ComputeBackendPreference>` (`CPU` vs `Vulkan (GPU)`/`Metal (GPU)`), replace `[1, 2, 4, 6, 8]` dropdown with a dynamic `Slider` (`1..logicalCores`, discrete divisions) + `Khuyến nghị: K / N luồng` helper, and show fallback warning text only when `status.backendFallbackReason != null` (keeping explicit `CPU` selection clean).
- **Alternatives considered**: Applying backend/thread changes only on app restart. Rejected because users actively benchmark `CPU` vs `Vulkan` inside `Engine & Cài đặt` and expect immediate switching + fresh telemetry.

### 3. Windows Native WinHTTP Client (`win_http`) & Downloader Hardening
- **Decision**:
  - Add `win_http: ^0.2.3` to `apps/onas_app/pubspec.yaml` and create a small `createDefaultHttpClient()` factory in `tts_asset_manager.dart` (or a sibling helper) returning `WinHttpClient.defaultConfiguration()` when `Platform.isWindows` and `http.Client()` on other platforms, while preserving `clientFactory` injection for `MockClient` tests.
  - Harden `TtsAssetManager._downloadSingleEntry`:
    1. Attach `User-Agent: onas-audio-asset-fetcher/1.0` to asset requests (matching `scripts/fetch_assets.py`).
    2. Add bounded retry (up to 3 attempts with `1s`, `2s` backoff) on transient `SocketException`/`ClientException`/`HttpException` (`5xx`/connection drops), resuming from existing `.part` bytes via `Range`.
    3. Add bounded retry (up to 5 attempts, `150ms` delay) around `partFile.rename(targetFile.path)` on Windows to survive transient `FileSystemException` locks from Windows Defender scanning newly written `.bin` files.
    4. Throttle `notifyListeners()` during chunk streaming to at most once every `100ms` (always notifying on completion/error/cancel).
- **Alternatives considered**: Exporting Windows `ROOT`/`CA` stores via Win32 `crypt32` into Dart `SecurityContext`. `win_http` was chosen because it also handles AIA intermediate certificates and Windows system proxies natively via WinHTTP/Schannel without custom C++ FFI code.

### 4. Cross-Platform App Branding (`Onas Audio`) & `OnasAudio.exe`
- **Decision**:
  - Update display titles to `Onas Audio` in `apps/onas_app/windows/runner/main.cpp`, `apps/onas_app/android/app/src/main/AndroidManifest.xml`, `apps/onas_app/ios/Runner/Info.plist`, `apps/onas_app/macos/Runner/Configs/AppInfo.xcconfig`, `apps/onas_app/linux/runner/my_application.cc`, `apps/onas_app/web/index.html`, and `apps/onas_app/web/manifest.json`.
  - Update Windows binary name to `OnasAudio` (`OnasAudio.exe`) in `apps/onas_app/windows/CMakeLists.txt`, `apps/onas_app/windows/runner/Runner.rc` (`InternalName` & `OriginalFilename`), `scripts/installer/onas_audio.iss`, and `scripts/test_windows_smtc.ps1`.
  - Keep `CompanyName = "com.onas"`, `ProductName = "Onas Audio"`, `com.onas.onas_app` bundle/application IDs, and `pubspec.yaml` `name: onas_app` unchanged so existing Drift SQLite databases, cached WAVs, downloaded `vieneu` assets, and SMTC AUMID (`com.onas.onas_app`) continue working without migration.
  - `.github/workflows/app-ci-release.yml` packages `apps\onas_app\build\windows\x64\runner\Release\*` via wildcard, so the portable zip requires no workflow changes.

## Risks / Trade-offs

- **[Risk] `package:win_http` compatibility with Dart `^3.13.5` or streamed `Range` / `206` responses on large `188 MB` GGUF downloads** → Verify `flutter pub get`, `dart analyze`, and a Windows `win_http` download/stream smoke check first during implementation; if `win_http` exhibits streaming/dependency issues, fall back cleanly to the Win32 `crypt32` `SecurityContext` loader in `windows/runner/`.
- **[Risk] Changing `init_engine` signature and `EngineStatus` updates `frb_generated.dart` and modifies `NATIVE_HASH`** → Tier 1 `native-bundle.yml` will rebuild `onas-core` (`~1-2 min`) while reusing cached `audiocpp-<target>-<AUDIOCPP_SHA>.tar.gz` archives.
- **[Risk] Changing `BINARY_NAME` to `OnasAudio` breaks any undocumented script referencing `onas_app.exe`** → Audit all repo references (`scripts/installer/onas_audio.iss`, `scripts/test_windows_smtc.ps1`, docs/tests) and verify `flutter build windows --release` emits `OnasAudio.exe`.
