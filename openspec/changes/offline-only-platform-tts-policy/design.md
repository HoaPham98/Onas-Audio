# Design

## Context

See [proposal.md](proposal.md) for motivation and scope. Currently:
- `apps/onas_app` supports an OpenAI-compatible remote TTS provider (`OpenAiRemoteTtsClient` + `TtsProviderMode`) alongside local synthesis.
- `crates/onas-core` unconditionally links `audio.cpp` (`build.rs`, `ffi.rs`, `g2p.rs`) across Windows, Android, iOS, macOS, and Linux, while `ort` (`load-dynamic`) is enabled only for Windows and Android, and `TtsAssetManager` downloads only `onnx/vipocket_tts_v1_fp16.onnx`.
- `.github/workflows/native-bundle.yml` and `.github/workflows/app-ci-release.yml` build `windows-x64`, `android-arm64`, and `ios-arm64` (omitting `linux-x64` and `macos-arm64`), do not bundle `onnxruntime.dll` into Windows `native-out/`, and have a path mismatch in Android `ONAS_PREBUILT_DIR`.

Architectural alignment:
- Follows `knowledge/architecture/monorepo-flutter-rust.md`: `onas-core` remains a stateless 1x synthesis & WAV utility engine on a single `SynthWorker` thread; Flutter owns UI, Drift persistence, file-based audio playback, and asset downloads.
- Follows `knowledge/devops/cicd-native-assets.md`: `apps/onas_app/hook/build.dart` MUST NOT compile `audio.cpp` from source; `audio.cpp` continues to be built in Tier 1 (`.github/workflows/native-bundle.yml`) or prebuilt locally, and now only for Desktop targets (`windows`, `linux`, `macos`).

## Goals / Non-Goals

**Goals:**
- Enforce an offline-only architecture by removing `OpenAiRemoteTtsClient` and all remote TTS UI/scheduler/repository branches cleanly.
- Split `crates/onas-core` cleanly between Desktop (`windows`, `linux`, `macos`: `audio.cpp` + `ort` FP32) and Mobile (`android`, `ios`: `ort` FP16 only, zero `audio.cpp` C++/linker dependencies).
- Enable `ort` 1.22.0 across all 5 OS targets (`load-dynamic` on Desktop + Android; static `system` linking on iOS).
- Keep a single `LocalTtsEngineKind::ViPocketV1` API/UI abstraction while resolving `vipocket_tts_v1_fp32.onnx` on Desktop and `vipocket_tts_v1_fp16.onnx` on Mobile.
- Complete 5-platform Native Assets bundling (`hook/build.dart`) and two-tier GitHub Actions CI/release workflows (`windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`).

**Non-Goals:**
- Supporting online/remote TTS endpoints in any form.
- Running `VieNeu-TTS v3 Turbo` (`audio.cpp`) on Android or iOS.
- Supporting `vipocket_tts_v1_int8_fp16.onnx` or user-selectable FP16/FP32 overrides.
- Modifying the `third_party/audio.cpp` C ABI (`>= 0.5.0`) contract.

## Decisions

### 1. Rust Desktop vs. Mobile Compilation Boundary (`crates/onas-core`)
- **Decision**: Gate `audio.cpp` (`build.rs`, `ffi.rs`, `g2p.rs`, `sea-g2p-rs` dependency in `Cargo.toml`, and `VieNeuV3Turbo` worker/asset branches in `engine.rs`) behind `#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]`. Keep `LocalTtsEngineKind::VieNeuV3Turbo` in the FRB enum signature so generated Rust/Dart types stay uniform across platforms, while `engine.rs` on mobile (`#[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]`) immediately returns a descriptive unsupported-platform `Err` if `VieNeuV3Turbo` is requested.
- **Rationale**: Eliminates CMake Vulkan/Metal `audio.cpp` builds and `libc++_shared.so`/`libomp.so`/`libaudiocpp.a` from mobile binaries while keeping a single cross-platform FRB API surface (`frb_generated.rs` / `frb_generated.dart` does not diverge per OS).
- **Alternative Considered**: Removing `VieNeuV3Turbo` from `LocalTtsEngineKind` via Cargo features with platform-specific FRB codegen. Rejected because `flutter_rust_bridge` generates one shared Dart/Rust binding file checked into Git.

### 2. ONNX Runtime (`ort = "2.0.0-rc.10"`) Strategy Across All 5 OSes
- **Decision**:
  - **Windows (`x64`), Linux (`x64`), macOS (`arm64`), Android (`arm64`)**: Enable `ort` with `default-features = false, features = ["load-dynamic"]`. `vipocket_onnx.rs` resolves the shared library path dynamically:
    - Windows: `ORT_DYLIB_PATH` -> `<exe_dir>/onnxruntime.dll` -> `third_party/onnxruntime/windows-x64/onnxruntime.dll` -> `onnxruntime.dll`
    - Linux: `ORT_DYLIB_PATH` -> `<exe_dir>/lib/libonnxruntime.so` / `<exe_dir>/libonnxruntime.so` -> `third_party/onnxruntime/linux-x64/libonnxruntime.so` -> `libonnxruntime.so`
    - macOS: `ORT_DYLIB_PATH` -> `@executable_path/../Frameworks/libonnxruntime.dylib` / `<exe_dir>/libonnxruntime.dylib` -> `third_party/onnxruntime/macos-arm64/libonnxruntime.dylib` -> `libonnxruntime.dylib`
    - Android: `ORT_DYLIB_PATH` -> `libonnxruntime.so` (packaged into APK by `com.microsoft.onnxruntime:onnxruntime-android:1.22.0` in `build.gradle.kts`)
  - **iOS (`aarch64-apple-ios`)**: Enable `ort` without `load-dynamic` (`default-features = false`), using `ORT_STRATEGY=system` + `ORT_LIB_LOCATION` pointing to the static `onnxruntime` library extracted from the official `onnxruntime-c` 1.22.0 iOS XCFramework/podspec archive (linking `c++` and Apple `Foundation`/`Accelerate` frameworks in `build.rs` when `target_os == "ios"`). `vipocket_onnx.rs` initializes `ort::init().with_name("onas-vipocket").commit()` statically without `dlopen`.
- **Rationale**: iOS restricts arbitrary dynamic library loading and Microsoft does not ship desktop-style `.dylib` releases for `aarch64-apple-ios`. Static linking `onnxruntime-c` into `libonas_core.dylib` preserves the existing single-asset iOS `hook/build.dart` packaging (`libonas_core.dylib` only) established in `knowledge/devops/cicd-native-assets.md`.
- **Alternative Considered**: Embedding `onnxruntime.xcframework` via CocoaPods in `apps/onas_app/ios/Podfile`. Rejected because `onas-core` owns `ort` directly and bundling a separate framework complicates `ONAS_PREBUILT_DIR` / `hook/build.dart` parity.

### 3. Platform-Aware ViPocket Model Variant (FP16 vs. FP32)
- **Decision**: Keep a single `LocalTtsEngineKind.viPocketV1` enum in Rust and Dart. Add a platform helper in both `crates/onas-core/src/engine.rs` and `apps/onas_app/lib/services/tts_asset_manager.dart`:
  - Mobile (`android`, `ios`): `models/vipocket_tts_v1_fp16.onnx` (`21,201,948` bytes, SHA-256 `3842a6720ca1b8c25627ed8d0dc0d66bbdedc4c1658ac8fadda8429dca762cee`).
  - Desktop (`windows`, `linux`, `macos`): `models/vipocket_tts_v1_fp32.onnx` (from `https://huggingface.co/mahpaoh/ViPocket-TTS-v1/resolve/main/onnx/vipocket_tts_v1_fp32.onnx`).
  - Both share `<root>/g2p/sea_g2p.bin` (`v0.11.0`, `62,829,820` bytes) and `AudioCacheManager` voice namespace `vipocket_v1:n..._l..._w...` (since FP16 and FP32 never run on the same OS, cache keys cannot collide).
- **Important Pre-Implementation Step**: Exact byte length and SHA-256 of `onnx/vipocket_tts_v1_fp32.onnx` MUST be fetched and verified from `mahpaoh/ViPocket-TTS-v1` in Task Group 1 of `/opsx-apply` before hardcoding them in `TtsAssetManifest`.
- **Rationale**: Single enum avoids duplicating UI cards, Drift keys, or `SpeechEngineService` variants while guaranteeing Desktop gets original FP32 accuracy and Mobile keeps the compact FP16 footprint.

### 4. Online TTS Removal & Drift `AppSettings` Migration
- **Decision**:
  - Delete `apps/onas_app/lib/services/openai_remote_tts_client.dart` and remove `TtsProviderMode`, `RemoteTtsConfig`, `RemoteVoiceOption`, and all `isRemoteMode` / remote config fields from `PersistedAppSettings`, `TtsController`, `SynthesisScheduler`, `ChapterPlaybackCoordinator`, `PlayerController`, `PreRenderQueueController`, `VoicesEngineScreen`, and `PocHomeScreen`.
  - In `AudiobookRepository` (`AppSettings` is a key-value table in `onas_database.dart`), stop reading/writing remote keys (`ttsProviderMode`, `remoteBaseUrl`, etc.) so any leftover rows in existing user SQLite files are harmlessly ignored without requiring a destructive Drift schema migration.
  - Enforce platform policy on load in `AudiobookRepository` / `TtsController`: on Mobile (`android`, `ios`, or injected `isMobile` override for unit tests), coerce any persisted `localTtsEngine` (including `'vieNeuV3Turbo'`, `'kokoroViWeb'`, `'kokoroViLite'`) to `LocalTtsEngineKind.viPocketV1`. On Desktop, migrate only legacy Kokoro strings to `viPocketV1` and preserve `vieNeuV3Turbo` or `viPocketV1`.
- **Rationale**: Key-value `AppSettings` storage makes removing remote keys backward-compatible with zero SQL schema bump risk.

### 5. Native Assets Hook (`hook/build.dart`) & 5-Platform CI/CD
- **Decision**:
  - Update `apps/onas_app/hook/build.dart`:
    - Desktop (`OS.windows`, `OS.linux`, `OS.macOS`): bundle `audiocpp` (`audiocpp.dll` / `libaudiocpp.so` / `libaudiocpp.dylib`) AND ONNX Runtime (`onnxruntime.dll` / `libonnxruntime.so` / `libonnxruntime.dylib`, resolved from `ONNXRUNTIME_BIN_DIR`, `third_party/onnxruntime/<target>`, or `prebuiltDir`). Fail fast if desktop `audiocpp` is missing; bundle ONNX Runtime cleanly (required in `ONAS_PREBUILT_DIR` / CI, searched locally).
    - Mobile (`OS.android`, `OS.iOS`): NEVER resolve `AUDIOCPP_BIN_DIR`, NEVER bundle `libaudiocpp.*`, `libc++_shared.so`, or `libomp.so`, and pass `AUDIOCPP_BIN_DIR` only on Desktop.
  - Update `.github/workflows/native-bundle.yml`:
    - Expand matrix to 5 targets: `windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`.
    - Run `audio.cpp` CMake + `audiocpp-<target>-<AUDIOCPP_CACHE_KEY>.tar.gz` caching ONLY when `matrix.target` is a desktop target (`windows-x64` Vulkan AVX2, `linux-x64` Vulkan/CPU, `macos-arm64` Metal).
    - Fetch/cache official Microsoft ONNX Runtime `1.22.0` per target:
      - `windows-x64` -> `onnxruntime.dll` into `native-out/`
      - `linux-x64` -> `libonnxruntime.so` (+ symlinked SONAME if needed) into `native-out/`
      - `macos-arm64` -> `libonnxruntime.dylib` into `native-out/`
      - `ios-arm64` -> `onnxruntime-c` static archive/XCFramework (`ORT_STRATEGY=system`, `ORT_LIB_LOCATION`) linked into `libonas_core.dylib`.
  - Update `.github/workflows/app-ci-release.yml`:
    - Fix `build-android` `ONAS_PREBUILT_DIR` path to `${{ github.workspace }}/apps/onas_app/.dart_tool/onas_prebuilt`.
    - Add `build-linux` (`ubuntu-latest`, `flutter build linux --release`, tar.gz packaging) and `build-macos` (`macos-latest`, `flutter build macos --release`, zip packaging).
    - Update `check-native-cache`, `ensure-native-*`, and `publish-release` to cover all 5 targets.

## Risks / Trade-offs

- **iOS `ort` static linking symbol/framework requirements** -> Mitigation: Verify exact static archive extraction and linker flags (`-lc++`, `Foundation`, `Accelerate`, or `CoreML` if enabled) in Tier 1 `native-bundle.yml` for `aarch64-apple-ios` against `onnxruntime-c` 1.22.0 iOS binary release before tagging a release.
- **Linux/macOS `audio.cpp` CI dependencies (Vulkan/Metal/Ninja/CMake)** -> Mitigation: On `macos-arm64`, Xcode + Metal SDK are preinstalled on `macos-latest` (`-DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON`); on `linux-x64`, install `libvulkan-dev` / `glslc` (or fall back to portable CPU `-DGGML_VULKAN=OFF` if headless Vulkan headers are unavailable, though `libvulkan-dev` + `glslc` is standard on `ubuntu-latest`).
- **Linux `libonnxruntime.so` SONAME resolution (`libonnxruntime.so.1.22.0` vs `libonnxruntime.so`)** -> Mitigation: Bundle `libonnxruntime.so` (copying the versioned `.so` to `libonnxruntime.so` so both `vipocket_onnx.rs` and Dart Native Assets resolve a single concrete filename without broken symlinks in tarballs/CodeAssets).
- **Unknown exact SHA-256 of `vipocket_tts_v1_fp32.onnx` at plan time** -> Mitigation: Explicit first task in `tasks.md` fetches and verifies the exact byte size and SHA-256 directly from `mahpaoh/ViPocket-TTS-v1` on Hugging Face before updating `TtsAssetManifest`.
