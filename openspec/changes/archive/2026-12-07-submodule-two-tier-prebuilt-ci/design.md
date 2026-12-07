# Design

## Context

See `proposal.md` for motivation. Under `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`, `apps/onas_app/hook/build.dart` MUST NOT invoke a full CMake source build of `audio.cpp` during Flutter builds or tests. Instead, `third_party/audio.cpp` (`https://github.com/0xShug0/audio.cpp.git`) serves as the pinned upstream source for Tier 1 native artifact builds, while Tier 2 Flutter CI and release builds consume prebuilt platform bundles (`windows-x64`, `android-arm64`, `ios-arm64`) via `ONAS_PREBUILT_DIR`.

## Goals / Non-Goals

**Goals:**
- Support a clean two-tier CI/CD workflow (`native-bundle.yml` + `app-ci-release.yml`) where Dart/Flutter-only changes skip Rust/C++/NDK/Vulkan SDK completely (`~1–2` min builds) and Rust-only changes reuse the cached C++ `audiocpp` build for `AUDIOCPP_SHA`.
- Wire complete cross-OS support across Windows x64 (Vulkan), Android arm64 (Vulkan + OpenMP), and iOS arm64 (Metal embedded shader library + self-contained static `libaudiocpp.a`).
- Keep local developer ergonomics seamless on Windows/macOS/Linux without breaking existing side-by-side `audio.cpp` builds (`../../../audio.cpp/build-vieneu*` fallback).

**Non-Goals:**
- Modifying `audio.cpp` C ABI (`>= 0.5.0`) or `crates/onas-core/src/*.rs` synthesis logic.
- Compiling `audio.cpp` inside `apps/onas_app/hook/build.dart`.
- Supporting macOS Desktop or Linux Desktop release packaging in the initial CI matrix (easy follow-up via the same matrix structure).

## Decisions

### 1. Upstream Public Submodule (`third_party/audio.cpp`)
- Pin `https://github.com/0xShug0/audio.cpp.git` (public HTTPS URL, matching upstream `audio.cpp` where PR changes are merged) at `third_party/audio.cpp`.
- Because `ggml` and `sentencepiece` are already vendored in `audio.cpp` (`external/ggml`, `external/sentencepiece`) and the only nested submodule (`external/audio.cpp-server-frontends`) is disabled by `-DAUDIOCPP_BUILD_SERVER_FRONTENDS=OFF`, CI jobs check out `third_party/audio.cpp` **without** `--recursive` and Tier 2 Dart-only jobs skip submodule checkout completely (`submodules: false`).

*Alternative rejected*: Separate upstream release tags in a third tier. Rejected per user preference for a unified two-tier monorepo pipeline with submodule pinning.

### 2. Cross-Platform Deterministic Hash Script (`scripts/native_hash.py`)
Computes two 12-character SHA-256 prefixes normalized with `/` path separators and `\n` line endings (avoiding Windows CRLF drift):
- `AUDIOCPP_SHA`: Commit SHA of `third_party/audio.cpp` (via `git rev-parse HEAD:third_party/audio.cpp` or `git ls-tree`).
- `NATIVE_HASH`: SHA-256 of `AUDIOCPP_SHA` + `Cargo.lock` + sorted files under `crates/onas-core/` (`Cargo.toml`, `rust-toolchain.toml`, `build.rs`, `src/**/*.rs`) + `apps/onas_app/lib/src/rust/frb_generated.dart`.
Including `frb_generated.dart` guarantees that prebuilt `onas_core` libraries always match FRB v2's `rustContentHash` (`contentHash` runtime check in `RustLib.init()`).

### 3. Three-Mode `apps/onas_app/hook/build.dart` & `crates/onas-core/build.rs`
Inspecting `.dart_tool/hooks_runner/onas_app/*/output.json` confirms `FlutterRustBridgeNativeAssetsBuilder` registers the Rust shared library under `id = "package:onas_app/src/rust/frb_generated.io.dart"` (`name: 'src/rust/frb_generated.io.dart'`). Therefore `hook/build.dart` implements three explicit modes:
1. **`ONAS_SKIP_NATIVE_BUILD=1`**: Return immediately after registering nothing (used only on Tier 2 PR jobs running mocked `flutter test` on `ubuntu-latest` without native binaries).
2. **`ONAS_PREBUILT_DIR` set**:
   - Emit prebuilt `onas_core` (`onas_core.dll` / `libonas_core.so` / `libonas_core.dylib`) with `name: 'src/rust/frb_generated.io.dart'` and `DynamicLoadingBundled()`.
   - For non-iOS targets (`targetOS != OS.iOS`), also bundle `audiocpp` (`name: 'audiocpp'`) and Android runtime libs (`libc++_shared.so`, `libomp.so` if present).
   - Return early **without calling `FlutterRustBridgeNativeAssetsBuilder`** (zero Cargo / Rust toolchain needed).
3. **Default (Local Dev / Tier 1 Native Build)**:
   - On `targetOS != OS.iOS`, resolve `AUDIOCPP_BIN_DIR` -> `<repo>/third_party/audio.cpp/build-vieneu*` -> `<repo>/../audio.cpp/build-vieneu*` (legacy sibling fallback) and bundle dynamic `audiocpp` (+ Android runtime libs).
   - On `targetOS == OS.iOS`, pass `AUDIOCPP_BIN_DIR` to Cargo (`extraCargoEnvironmentVariables`) for static linking into `libonas_core.dylib` without registering a loose `libaudiocpp.dylib`.
   - Run `FlutterRustBridgeNativeAssetsBuilder(cratePath: '../../crates/onas-core', ...)`.

In `crates/onas-core/build.rs`:
- Resolve `AUDIOCPP_BIN_DIR`, else `<workspace>/third_party/audio.cpp/build-vieneu/bin`, else legacy `<workspace>/../audio.cpp/build-vieneu/bin`.
- Emit OS-appropriate `cargo:rerun-if-changed` paths (`.dll`/`.lib` on Windows, `.so` on Linux/Android, `.dylib` on macOS, `.a` on iOS).
- When `CARGO_CFG_TARGET_OS == "ios"`, emit `rustc-link-lib=static=audiocpp`, `rustc-link-lib=c++`, and `rustc-link-lib=framework=Metal`, `Foundation`, `Accelerate`.

### 4. Tier 1 Build Matrix & iOS Self-Contained `libaudiocpp.a`
| Target | Runner & Toolchain | CMake Flags | Packaged Bundle (`onas-native-<target>-<NATIVE_HASH>.tar.gz`) |
| :--- | :--- | :--- | :--- |
| `windows-x64` | `windows-latest` + Vulkan SDK + Ninja + MSVC | `-DGGML_VULKAN=ON -DAUDIOCPP_MODELS=vieneu_v3_turbo -DAUDIOCPP_BUILD_C_API=ON -DBUILD_SHARED_LIBS=OFF` | `onas_core.dll`, `audiocpp.dll` |
| `android-arm64` | `ubuntu-latest` + Android NDK (`arm64-v8a`, API 29) + Ninja + `aarch64-linux-android` Rust target | `-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-29 -DANDROID_STL=c++_shared -DGGML_VULKAN=ON -DGGML_OPENMP=ON -DAUDIOCPP_MODELS=vieneu_v3_turbo -DAUDIOCPP_BUILD_C_API=ON -DBUILD_SHARED_LIBS=OFF` | `libonas_core.so`, `libaudiocpp.so`, `libc++_shared.so`, `libomp.so` |
| `ios-arm64` | `macos-latest` + Xcode + `aarch64-apple-ios` Rust target | `-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DENGINE_ENABLE_OPENMP=OFF -DENGINE_ENABLE_ANE=OFF -DAUDIOCPP_BUILD_C_API=ON -DAUDIOCPP_BUILD_C_API_STATIC=ON -DAUDIOCPP_MODELS=vieneu_v3_turbo` | `libonas_core.dylib` (statically linking merged `libaudiocpp.a` created via `libtool -static`) |

Because `audio.cpp`'s `audiocpp_static` target does not archive transitive dependencies (`libengine_runtime.a`, `libengine_core.a`, `libggml*.a`, `libsentencepiece.a`, `libcjson_vendor.a`, `libyaml_vendor.a`) into a single `.a`, Tier 1 runs `libtool -static -o bin/libaudiocpp.a ...` after building `audiocpp_static` so `crates/onas-core` links cleanly in a single archive without `@rpath` dylib signing issues.

### 5. Durable GitHub Releases Storage (`native-cache`) & Tier 2 Orchestration
- Both `audiocpp-<target>-<AUDIOCPP_SHA>.tar.gz` and `onas-native-<target>-<NATIVE_HASH>.tar.gz` (plus `.sha256` checksum files) are uploaded to a rolling pre-release on GitHub Releases (`native-cache`) instead of relying solely on `actions/cache` (which has a 10 GB cap and 7-day idle eviction).
- Tier 2 (`app-ci-release.yml`) computes `NATIVE_HASH`:
  - Runs `dart analyze` + mocked `flutter test` fast on `ubuntu-latest` with `ONAS_SKIP_NATIVE_BUILD=1`.
  - For build/release jobs (`main` push, release tag `v*`, or `workflow_dispatch`), checks `native-cache` release assets for `onas-native-<target>-<NATIVE_HASH>.tar.gz`; if any target is missing, calls `native-bundle.yml` via `workflow_call`, then downloads + verifies SHA-256 into `ONAS_PREBUILT_DIR` and builds:
    - Windows x64 Release (`flutter build windows --release`)
    - Android arm64 APK/AAB (`flutter build apk --release --target-platform android-arm64` / `appbundle`)
    - iOS arm64 unsigned build (`flutter build ios --release --no-codesign`, ready for signing once Apple certificates are configured).

### 6. Committed FRB Generated Code
- Keep `crates/onas-core/src/frb_generated.rs` and `apps/onas_app/lib/src/rust/*.dart` committed to Git so Tier 2 CI and pure-Dart developers never require `flutter_rust_bridge_codegen` or Rust.
- Add `.gitattributes` marking `**/frb_generated.* linguist-generated=true` to collapse generated diffs in PR reviews.

## Risks / Trade-offs

- **iOS Code Signing Not Yet Configured** → Tier 2 uses `flutter build ios --release --no-codesign` to verify full Xcode + native bundling on CI; App Store `.ipa` distribution requires adding Apple certificate/provisioning profile secrets later.
- **Rolling `native-cache` Release Growth** → Over many months, accumulated `audiocpp-*` / `onas-native-*` archives increase release storage. Mitigation: retain the latest N hashes via periodic cleanup or manual prune of superseded hashes.
- **Windows Vulkan SDK Setup on `windows-latest`** → Installing Vulkan SDK takes ~1–2 minutes on a cold Tier 1 Windows C++ miss; mitigated by only running Tier 1 CMake when `AUDIOCPP_SHA` changes.
- **Uncommitted Local Workspace Setup** → `onas-audio` currently has no `git remote` configured locally; GitHub Actions execution takes effect once pushed to GitHub.
