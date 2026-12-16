---
type: CI/CD Pipeline
title: CI/CD & Flutter Native Assets Pipeline
description: Two-tier build pipeline using pinned upstream audio.cpp submodule, deterministic native hashes, GitHub Releases prebuilt cache, and three-mode Flutter Native Assets hook.
tags: [cicd, flutter, native-assets, github-actions, android, ios, windows, submodule]
timestamp: 2026-12-05T09:58:00+07:00
status: stable
---

# CI/CD & Flutter Native Assets Pipeline

## Design Principle
Compiling `audio.cpp` (`ggml` + `sentencepiece` + Vulkan/Metal shaders) from source inside every Flutter build or `flutter test` invocation is slow and brittle. The repository separates native engine compilation from Flutter builds using a **two-tier pipeline** backed by the pinned upstream submodule `third_party/audio.cpp` (`https://github.com/0xShug0/audio.cpp.git`).

## Two-Tier Pipeline Overview

```text
+-----------------------------------------------------------------------------+
|  Tier 1: .github/workflows/native-bundle.yml (Rolling Release: native-cache)|
+-----------------------------------------------------------------------------+
|  Hash Keys (scripts/native_hash.py):                                        |
|    AUDIOCPP_SHA       = 12-char commit of third_party/audio.cpp             |
|    AUDIOCPP_CACHE_KEY = 12-char SHA-256(AUDIOCPP_SHA + native-bundle.yml)   |
|    NATIVE_HASH        = 12-char SHA-256(AUDIOCPP_SHA + native-bundle.yml    |
|                         + crates/onas-core/** + Cargo.lock + frb_generated) |
|                                                                             |
|  1. Restore or build audiocpp-<target>-<AUDIOCPP_CACHE_KEY>.tar.gz:         |
|     - windows-x64   : MSVC + Vulkan SDK (GGML_VULKAN=ON, portable AVX2,     |
|                       no GGML_NATIVE / no AVX-512)                          |
|     - android-arm64 : NDK r27c API 29 + Ninja (GGML_VULKAN=ON, OPENMP=ON)   |
|     - ios-arm64     : Xcode iOS 15+ (GGML_METAL=ON, GGML_METAL_EMBED_LIBRARY|
|                       + AUDIOCPP_BUILD_C_API_STATIC=ON + libtool -static)   |
|  2. Build crates/onas-core -> onas-native-<target>-<NATIVE_HASH>.tar.gz     |
|     + .sha256 uploaded to GitHub Release `native-cache`.                    |
+--------------------------------------+--------------------------------------+
                                       | Downloaded & SHA-256 verified
                                       v
+-----------------------------------------------------------------------------+
|  Tier 2: .github/workflows/app-ci-release.yml                               |
+-----------------------------------------------------------------------------+
|  1. Fast PR / Push Check (ubuntu-latest, ~1 min):                           |
|     - ONAS_SKIP_NATIVE_BUILD=1 -> dart analyze & flutter test               |
|  2. Release / Main App Builds (windows-x64, android-arm64, ios-arm64):      |
|     - Check `native-cache` for NATIVE_HASH; call Tier 1 via workflow_call   |
|       only if missing.                                                      |
|     - Download prebuilt bundle into ONAS_PREBUILT_DIR (Cargo skipped).      |
|     - flutter build windows --release / apk + appbundle / ios --no-codesign |
+-----------------------------------------------------------------------------+
```

## Three-Mode `apps/onas_app/hook/build.dart` Contract

1. **`ONAS_SKIP_NATIVE_BUILD=1`**: Exits early for mocked `flutter test` runs on CI without native binaries.
2. **`ONAS_PREBUILT_DIR`**: Registers prebuilt `onas_core` under `CodeAsset(name: 'src/rust/frb_generated.io.dart')` (`DynamicLoadingBundled`) plus `audiocpp` (and Android `libc++_shared.so` / `libomp.so`) on non-iOS targets, bypassing `FlutterRustBridgeNativeAssetsBuilder` and Cargo completely.
3. **Default (Local Dev / Tier 1)**: Resolves `AUDIOCPP_BIN_DIR` -> `third_party/audio.cpp/build-vieneu*` -> sibling `../audio.cpp/build-vieneu*`, bundles dynamic `audiocpp` on non-iOS targets, and builds `crates/onas-core` via FRB hooks.

## Platform-Specific Requirements

### Mobile (`android`, `ios`) — `ViPocket-TTS v1` Only (No `audio.cpp`)
- `crates/onas-core` gates `audio.cpp` (`build.rs`, `ffi.rs`, `g2p.rs`, `sea-g2p-rs`) behind `cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))` and links only ONNX Runtime 1.22.0:
  - **Android (`arm64-v8a`)**: `ort` (`load-dynamic`) with `com.microsoft.onnxruntime:onnxruntime-android:1.22.0` in `build.gradle.kts`; `hook/build.dart` emits only `libonas_core.so` (no `libaudiocpp.so`, `libc++_shared.so`, or `libomp.so`).
  - **iOS (`aarch64-apple-ios`)**: `ort` statically linked via `ORT_STRATEGY=system` + `ORT_LIB_LOCATION` against `onnxruntime-c` 1.22.0 iOS XCFramework (`c++`, `Foundation`, `Accelerate`), emitting only `libonas_core.dylib`.

### Desktop (`windows-x64`, `linux-x64`, `macos-arm64`) — `VieNeu-TTS v3 Turbo` + `ViPocket-TTS v1` (FP32)
- `crates/onas-core` links dynamic `audiocpp` (`audiocpp.dll` / `libaudiocpp.so` / `libaudiocpp.dylib`) and `ort` (`load-dynamic`), and `hook/build.dart` bundles both `audiocpp` and ONNX Runtime (`onnxruntime.dll` / `libonnxruntime.so` / `libonnxruntime.dylib`).
- **Windows**: `audio.cpp` built with Vulkan SDK (`GGML_VULKAN=ON`, portable AVX2, no `/arch:AVX512`), plus MSVC C++/OpenMP runtime DLLs (`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`, `vcomp140.dll`) staged into `Release/`.
- **Linux (`x64`)**: `audio.cpp` built with Vulkan (`GGML_VULKAN=ON`, portable AVX2) and bundled alongside `libonnxruntime.so`.
- **macOS (`arm64`)**: `audio.cpp` built with Metal (`GGML_METAL=ON`, `GGML_METAL_EMBED_LIBRARY=ON`) and bundled alongside `libonnxruntime.dylib`.
- Keep large runtime assets (`vieneu-v3-turbo-q8_0.gguf`, `vipocket_tts_v1_fp32.onnx` / `fp16.onnx`, `sea_g2p.bin`, voices) **outside** app installers; download into `app_support_dir` on first launch.
- **FRB Generated Files**: Committed to Git (`crates/onas-core/src/frb_generated.rs`, `apps/onas_app/lib/src/rust/*.dart`) and marked `**/frb_generated.* linguist-generated=true` in `.gitattributes`.
- **Local Windows Agent Sandbox Note**: Running `flutter` / `dart` CLI inside a restricted sandbox hangs on `D:\tools\flutter\bin\cache\lockfile`; invoke `flutter` and `dart` outside the sandbox (`BypassSandbox: true`).
