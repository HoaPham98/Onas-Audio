---
type: CI/CD Pipeline
title: CI/CD & Flutter Native Assets Pipeline
description: Two-tier build pipeline separating prebuilt audio.cpp native artifacts from Flutter + Rust Native Assets app builds.
tags: [cicd, flutter, native-assets, github-actions, android, ios, windows, macos]
timestamp: 2026-12-03T08:46:00+07:00
status: draft
---

# CI/CD & Flutter Native Assets Pipeline

## Design Principle
Compiling `audio.cpp` (`ggml` + `sentencepiece` + C++17) from source inside every Flutter build or `flutter test` invocation is slow and brittle. Separate native engine compilation from app builds using a **two-tier pipeline**.

## Two-Tier Pipeline Overview

```text
+-----------------------------------------------------------------------+
| Tier 1: audio.cpp Prebuilt Engine Artifacts (pinned by commit/tag)    |
+-----------------------------------------------------------------------+
|  windows-latest (MSVC x64)   --> audiocpp.dll + audiocpp.lib          |
|  ubuntu-latest (NDK arm64)   --> libaudiocpp.so (+ libc++_shared.so)  |
|  macos-latest (iOS arm64)    --> libaudiocpp.a (STATIC + Metal)       |
|  macos-latest (macOS arm64)  --> libaudiocpp.dylib                    |
+-----------------------------------+-----------------------------------+
                                    | Cached / downloaded by SHA256
                                    v
+-----------------------------------------------------------------------+
| Tier 2: onas-audio Monorepo CI/CD (PRs & Releases)                    |
+-----------------------------------------------------------------------+
|  1. Fast PR Checks:                                                   |
|     - cargo test --manifest-path crates/onas-core/Cargo.toml          |
|     - flutter analyze & flutter test                                  |
|  2. Flutter Native Assets Hook (apps/onas_app/hook/build.dart):       |
|     - Resolves target OS/arch from BuildInput                         |
|     - Locates prebuilt libaudiocpp (AUDIOCPP_DIR or local cache)      |
|     - Compiles crates/onas-core via native_toolchain_rust / FRB hooks |
|     - Registers CodeAssets (dynamic libs bundled; static on iOS)      |
|  3. Release Builds:                                                   |
|     - Windows: flutter build windows                                  |
|     - Android: flutter build appbundle / apk                          |
|     - iOS/macOS: flutter build ipa / macos                            |
+-----------------------------------------------------------------------+
```

## Platform-Specific Requirements

### iOS (`aarch64-apple-ios`)
- Build `audio.cpp` with `-DAUDIOCPP_BUILD_C_API_STATIC=ON -DAUDIOCPP_MODELS=vieneu_v3_turbo -DGGML_METAL=ON`.
- `crates/onas-core/build.rs` links static `audiocpp` plus Apple frameworks (`Metal`, `Foundation`, `Accelerate`).
- `hook/build.dart` emits a single bundled `onas_core` asset without loose `.dylib` files.

### Android (`arm64-v8a`)
- Build `audio.cpp` with Android NDK (API 26+, `arm64-v8a`, NEON/FP16 enabled, `GGML_OPENMP=OFF` or explicit `libomp` bundling).
- Bundle `libaudiocpp.so` and `libc++_shared.so` alongside `libonas_core.so` via `CodeAsset` (`DynamicLoadingBundled`).

### Windows (`x86_64-pc-windows-msvc`) & macOS (`aarch64-apple-darwin`)
- Bundle `audiocpp.dll` / `libaudiocpp.dylib` alongside `onas_core.dll` / `libonas_core.dylib`.
- Keep large runtime assets (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, voices) **outside** app installers; download into `app_support_dir` on first launch.
- **Local Windows Agent Sandbox Note**: Running `flutter` / `dart` CLI inside a restricted sandbox hangs on `D:\tools\flutter\bin\cache\lockfile`; invoke `flutter` and `dart` outside the sandbox (`BypassSandbox: true`), while reading `D:\tools\flutter\bin\cache\flutter.version.json` for version checks.

## Related
- [[monorepo-flutter-rust]]
- [[vieneu-v3-turbo-capi]]
