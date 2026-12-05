# Tasks

## 1. Upstream Submodule, `.gitattributes` & Deterministic Hash Script

- [x] 1.1 Add `https://github.com/0xShug0/audio.cpp.git` as Git submodule `third_party/audio.cpp` pinned to the merged upstream commit (keeping non-recursive clone compatible with vendored `ggml`/`sentencepiece`) and add `.gitattributes` marking `**/frb_generated.* linguist-generated=true`; verify `git submodule status` resolves cleanly.
- [x] 1.2 Create cross-platform `scripts/native_hash.py` (computing normalized `AUDIOCPP_SHA` and `NATIVE_HASH` across `third_party/audio.cpp`, `crates/onas-core/**`, `Cargo.lock`, and `apps/onas_app/lib/src/rust/frb_generated.dart`, with `--json` and `--github-output` flags) and verify deterministic output across repeated invocations with `python scripts/native_hash.py --json`.

## 2. Three-Mode `hook/build.dart` & Cross-OS `crates/onas-core/build.rs`

- [x] 2.1 Update `apps/onas_app/hook/build.dart` to implement: (a) `ONAS_SKIP_NATIVE_BUILD=1` early return for mocked Dart tests, (b) `ONAS_PREBUILT_DIR` bundling prebuilt `onas_core` under `CodeAsset(name: 'src/rust/frb_generated.io.dart')` plus dynamic `audiocpp` / Android runtime `.so` files on non-iOS targets without invoking Cargo, and (c) default local/Tier 1 path resolution (`AUDIOCPP_BIN_DIR` -> `third_party/audio.cpp/build-vieneu*` -> legacy `../../../audio.cpp/build-vieneu*`) with single-asset iOS `libonas_core.dylib` behavior.
- [x] 2.2 Update `crates/onas-core/build.rs` for cross-OS `rerun-if-changed` tracking, submodule `third_party/audio.cpp` fallback alongside legacy sibling `audio.cpp`, and iOS static linking (`static=audiocpp`, `c++`, `Metal`, `Foundation`, `Accelerate`); verify with `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `ONAS_SKIP_NATIVE_BUILD=1` `flutter test`, and a local `ONAS_PREBUILT_DIR` smoke `flutter build windows --release` (`BypassSandbox: true`).

## 3. Two-Tier GitHub Actions Workflows

- [x] 3.1 Create `.github/workflows/native-bundle.yml` (Tier 1 reusable + path-triggered workflow for `windows-x64` Vulkan + Ninja, `android-arm64` NDK API 29 Vulkan + OpenMP, and `ios-arm64` Metal embedded shaders + `libtool -static` fat `libaudiocpp.a`), caching `audiocpp` by `AUDIOCPP_SHA` and uploading `onas-native-<target>-<NATIVE_HASH>.tar.gz` + `.sha256` to rolling GitHub Release `native-cache`.
- [x] 3.2 Create `.github/workflows/app-ci-release.yml` (Tier 2 workflow running fast mocked `dart analyze` + `flutter test` with `ONAS_SKIP_NATIVE_BUILD=1`, checking `native-cache` release assets for `NATIVE_HASH`, calling `native-bundle.yml` via `workflow_call` only on miss, and building Windows Release, Android APK/AAB, and iOS `--no-codesign` using `ONAS_PREBUILT_DIR`); validate both workflow files parse cleanly as YAML via Python `pyyaml` / schema check.

## 4. OKF Documentation & Final Local Verification

- [x] 4.1 Update `knowledge/devops/cicd-native-assets.md` from `draft` to `stable` documenting the upstream submodule layout, two-tier GitHub Releases cache, three-mode `hook/build.dart`, and iOS `libtool -static` linking, and record the finalized setup in `knowledge/log.md`.
- [x] 4.2 Run final local verification after all edits: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `cd apps/onas_app; dart analyze; flutter test`, and `flutter build windows --release` (`BypassSandbox: true`).
