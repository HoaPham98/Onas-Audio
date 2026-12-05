# Proposal

## Why

Every `flutter build` and `flutter test` currently depends on local Cargo compilation and hardcoded Windows paths under `D:\projects\audio.cpp`, causing CI runners without Rust/NDK/Vulkan SDK or a local C++ build to fail, forcing Dart-only UI releases to rebuild native code unnecessarily, and leaving iOS `libaudiocpp.a` static linking unwired in `crates/onas-core/build.rs` and `apps/onas_app/hook/build.dart`. Pinning upstream `0xShug0/audio.cpp` as a Git submodule alongside a two-tier prebuilt CI/CD pipeline lets pure-Dart builds reuse cached native binaries for Windows x64 (Vulkan), Android arm64 (Vulkan), and iOS arm64 (Metal) while still rebuilding cleanly whenever Rust or the C++ submodule changes.

## What Changes

- **Upstream Public Submodule (`third_party/audio.cpp`)**: Pin upstream `https://github.com/0xShug0/audio.cpp.git` as a Git submodule (non-recursive checkout since `ggml` and `sentencepiece` are vendored inside `audio.cpp` and `AUDIOCPP_BUILD_SERVER_FRONTENDS=OFF`).
- **Deterministic Native Hash Script (`scripts/native_hash.py`)**: Compute normalized cross-OS hashes `AUDIOCPP_SHA` (submodule commit) and `NATIVE_HASH` (`AUDIOCPP_SHA` + `crates/onas-core/**` + `Cargo.lock` + `apps/onas_app/lib/src/rust/frb_generated.dart`) so C++ and Rust caches never drift across OSes or FRB v2 `contentHash` versions.
- **Three-Mode Native Assets Hook (`apps/onas_app/hook/build.dart`)**:
  - `ONAS_SKIP_NATIVE_BUILD=1`: Skip native asset bundling during mocked `flutter test` runs on Tier 2 CI (`ubuntu-latest`).
  - `ONAS_PREBUILT_DIR`: Bundle prebuilt `onas_core` under the exact FRB v2 `CodeAsset` identifier (`package:onas_app/src/rust/frb_generated.io.dart`) plus `audiocpp` / Android runtime libraries on non-iOS targets, bypassing Cargo compilation entirely.
  - Default (local dev / Tier 1): Resolve `AUDIOCPP_BIN_DIR`, then `third_party/audio.cpp/build-vieneu*`, then `../../../audio.cpp/build-vieneu*` (legacy local fallback), and invoke `FlutterRustBridgeNativeAssetsBuilder` (omitting loose `audiocpp` dylib bundling on iOS where it is statically linked).
- **Cross-OS & iOS Static Build Script (`crates/onas-core/build.rs`)**: Emit cross-OS `rerun-if-changed` directives, resolve submodule fallback paths, and emit `c++` plus Apple frameworks (`Metal`, `Foundation`, `Accelerate`) when targeting `ios`.
- **Two-Tier GitHub Actions CI/CD + `.gitattributes`**:
  - `.github/workflows/native-bundle.yml` (Tier 1): Build matrix for `windows-x64` (Vulkan + Ninja), `android-arm64` (NDK API 29 Vulkan + OpenMP), and `ios-arm64` (Metal embedded shader lib + `libtool -static` self-contained `libaudiocpp.a`), caching `audiocpp` by `AUDIOCPP_SHA` and publishing `onas-native-<target>-<NATIVE_HASH>.tar.gz` + `SHA256SUMS.txt` under rolling GitHub Release tag `native-cache`.
  - `.github/workflows/app-ci-release.yml` (Tier 2): Fast mocked PR checks (`dart analyze`, `flutter test`), automatic `NATIVE_HASH` lookup / Tier 1 `workflow_call` fallback on cache miss, and Flutter app builds for Windows Release, Android APK/AAB, and iOS `--no-codesign`.
  - `.gitattributes`: Mark committed FRB generated files (`**/frb_generated.* linguist-generated=true`).
  - OKF Update: Promote `knowledge/devops/cicd-native-assets.md` from `draft` to `stable` reflecting the finalized submodule + two-tier GitHub Releases design.

## Capabilities

### New Capabilities

<!-- None -->

### Modified Capabilities

- `flutter-native-assets-bridge`: Extend `Native Assets compilation and prebuilt engine bundling` with `ONAS_PREBUILT_DIR` (Cargo-free bundling using the FRB v2 asset ID), `ONAS_SKIP_NATIVE_BUILD=1` test bypass, iOS single-asset static-linked bundling, and add deterministic two-tier CI/CD native artifact caching requirements (`windows-x64` Vulkan, `android-arm64` Vulkan, `ios-arm64` Metal).

## Impact

- **Architecture & C ABI Contracts**: **No changes to `audio.cpp` C ABI (`>= 0.5.0`) or runtime TTS/audio behavior.** All changes affect build hooks, Cargo linking, submodule layout, CI workflows, and DevOps documentation; FRB generated files remain committed to Git.
- **Affected Files**:
  - New: `third_party/audio.cpp` (Git submodule), `scripts/native_hash.py`, `.gitattributes`, `.github/workflows/native-bundle.yml`, `.github/workflows/app-ci-release.yml`
  - Modified: `apps/onas_app/hook/build.dart`, `crates/onas-core/build.rs`, `knowledge/devops/cicd-native-assets.md`, `knowledge/log.md`
- **OKF References**:
  - `knowledge/devops/cicd-native-assets.md` (currently `draft` describing the initial prebuilt pipeline; will be promoted to `stable`).
  - `knowledge/architecture/monorepo-flutter-rust.md` (defines `apps/onas_app` <-> `crates/onas-core` <-> `libaudiocpp` boundaries and iOS static-link requirement).
  - `knowledge/engine/vieneu-v3-turbo-capi.md` (documents the `AUDIOCPP_MODELS=vieneu_v3_turbo` and C ABI `>= 0.5.0` constraints).
