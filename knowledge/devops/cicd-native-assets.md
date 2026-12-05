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
|    AUDIOCPP_SHA = 12-char commit of third_party/audio.cpp                   |
|    NATIVE_HASH  = 12-char SHA-256(AUDIOCPP_SHA + crates/onas-core/**        |
|                   + Cargo.lock + apps/onas_app/lib/src/rust/frb_generated.dart)
|                                                                             |
|  1. Restore or build audiocpp-<target>-<AUDIOCPP_SHA>.tar.gz:               |
|     - windows-x64   : MSVC + Vulkan SDK (GGML_VULKAN=ON)                    |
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

### iOS (`aarch64-apple-ios`)
- Build `audio.cpp` with `-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DAUDIOCPP_BUILD_C_API=ON -DAUDIOCPP_BUILD_C_API_STATIC=ON -DAUDIOCPP_MODELS=vieneu_v3_turbo -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DENGINE_ENABLE_OPENMP=OFF -DENGINE_ENABLE_ANE=OFF`.
- Merge `audiocpp_static` and its static dependencies (`libengine_runtime.a`, `libengine_core.a`, `libggml*.a`, `libsentencepiece.a`, vendor libs) via `libtool -static` into a self-contained `libaudiocpp.a`.
- `crates/onas-core/build.rs` links `static=audiocpp`, `c++`, and Apple frameworks (`Metal`, `Foundation`, `Accelerate`).
- `hook/build.dart` emits only `libonas_core.dylib` without loose `.dylib` files.

### Android (`arm64-v8a`)
- Build `audio.cpp` with Android NDK (`android-29`, `arm64-v8a`, `c++_shared`, `GGML_VULKAN=ON`, `GGML_OPENMP=ON`).
- Bundle `libaudiocpp.so`, `libc++_shared.so`, and `libomp.so` alongside `libonas_core.so` via `CodeAsset` (`DynamicLoadingBundled`).

### Windows (`x86_64-pc-windows-msvc`)
- Build `audio.cpp` with Vulkan SDK (`GGML_VULKAN=ON`) and bundle `audiocpp.dll` alongside `onas_core.dll`.
- Keep large runtime assets (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, voices) **outside** app installers; download into `app_support_dir` on first launch.
- **FRB Generated Files**: Committed to Git (`crates/onas-core/src/frb_generated.rs`, `apps/onas_app/lib/src/rust/*.dart`) and marked `**/frb_generated.* linguist-generated=true` in `.gitattributes`.
- **Local Windows Agent Sandbox Note**: Running `flutter` / `dart` CLI inside a restricted sandbox hangs on `D:\tools\flutter\bin\cache\lockfile`; invoke `flutter` and `dart` outside the sandbox (`BypassSandbox: true`).
