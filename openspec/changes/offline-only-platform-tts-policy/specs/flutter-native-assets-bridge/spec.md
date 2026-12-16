# Spec Delta: flutter-native-assets-bridge

## MODIFIED Requirements

### Requirement: Native Assets compilation and prebuilt engine bundling
The Flutter build hook SHALL bundle the native speech/audio engine and required runtime libraries without invoking a CMake source build of `audio.cpp`: on desktop (`windows`, `linux`, `macos`), compiling or bundling `onas_core` alongside `audiocpp` and ONNX Runtime 1.22.0 (`onnxruntime.dll`, `libonnxruntime.so`, `libonnxruntime.dylib`); on mobile (`android`, `ios`), compiling or bundling ONLY `onas_core` (with static-linked `onnxruntime-c` on iOS and Gradle `onnxruntime-android:1.22.0` on Android) without linking or bundling `audio.cpp`, `libc++_shared.so`, or `libomp.so`; supporting `ONAS_PREBUILT_DIR` to skip Cargo; and skipping native bundling when `ONAS_SKIP_NATIVE_BUILD=1`.

#### Scenario: Windows build bundles onas_core and audiocpp.dll
- **WHEN** the Flutter app is built or run on `windows`, `linux`, or `macos` (starting with Windows x64)
- **THEN** the Native Assets build hook compiles or stages `onas_core` and emits both `audiocpp` (`audiocpp.dll` / `libaudiocpp.so` / `libaudiocpp.dylib`) and ONNX Runtime (`onnxruntime.dll` / `libonnxruntime.so` / `libonnxruntime.dylib`) as bundled code assets

#### Scenario: Android arm64 build bundles Vulkan-enabled libaudiocpp.so with minSdk 29
- **WHEN** the Flutter app is built for Android `arm64-v8a` (`minSdk = 29` in `build.gradle.kts`)
- **THEN** Gradle supplies `com.microsoft.onnxruntime:onnxruntime-android:1.22.0` and the build hook emits ONLY `libonas_core.so` without requiring `AUDIOCPP_BIN_DIR` or bundling `libaudiocpp.so`, `libc++_shared.so`, or `libomp.so`

#### Scenario: Missing prebuilt audiocpp library fails fast
- **WHEN** the configured prebuilt `audiocpp` binary directory on desktop (`windows`, `linux`, `macos`) does not contain the expected library for the target platform
- **THEN** the build hook fails with an actionable error naming the expected path and environment override (`AUDIOCPP_BIN_DIR`)

#### Scenario: Prebuilt bundle mode skips Cargo compilation
- **WHEN** `ONAS_PREBUILT_DIR` is set to a directory containing prebuilt `onas_core` and target runtime binaries
- **THEN** the build hook emits the prebuilt Rust engine under the Dart bridge code-asset identifier alongside desktop `audiocpp` / ONNX Runtime libraries (without expecting `audiocpp` on mobile) and without invoking Cargo or requiring a Rust toolchain

#### Scenario: Mocked test mode skips native asset bundling
- **WHEN** `ONAS_SKIP_NATIVE_BUILD=1` is set during mocked Dart/Flutter test execution
- **THEN** the build hook returns cleanly without compiling Rust or requiring platform native binaries

#### Scenario: iOS build bundles single static-linked Rust engine asset
- **WHEN** the Flutter app targets `ios` arm64
- **THEN** `crates/onas-core` links statically against `onnxruntime-c` iOS XCFramework (without `libaudiocpp.a`, `Metal`, or `audio.cpp`) and the build hook emits only the bundled `libonas_core.dylib` asset

### Requirement: Two-tier deterministic native artifact pipeline
The CI/CD pipeline SHALL resolve native inputs from the pinned `third_party/audio.cpp` submodule, compute deterministic cross-platform `AUDIOCPP_SHA` and `NATIVE_HASH` keys, publish verified native bundles for all 5 targets (`windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`) to durable release storage, build `audio.cpp` C++ archives exclusively for the 3 desktop targets (`windows-x64`, `linux-x64`, `macos-arm64`), and rebuild only the layer whose hash misses.

#### Scenario: Dart-only UI release reuses prebuilt native bundle
- **WHEN** a pull request or release changes only Dart/Flutter or asset files without changing `crates/onas-core/**`, `Cargo.lock`, `frb_generated.dart`, `.github/workflows/native-bundle.yml`, or the `third_party/audio.cpp` commit
- **THEN** `NATIVE_HASH` matches existing release artifacts across `windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, and `ios-arm64`, CI skips Rust/C++ compilation and recursive submodule checkout, and Flutter builds download and verify the prebuilt bundle into `ONAS_PREBUILT_DIR`

#### Scenario: Rust-only change reuses cached audiocpp C++ build
- **WHEN** Rust code under `crates/onas-core/**` changes while `third_party/audio.cpp` remains at the same commit SHA
- **THEN** desktop targets restore cached `audiocpp` without running CMake, mobile targets (`android-arm64`, `ios-arm64`) compile `onas-core` directly against ONNX Runtime without `audio.cpp`, and Tier 1 publishes new `NATIVE_HASH` bundles

#### Scenario: Submodule bump rebuilds both C++ and Rust artifacts
- **WHEN** `third_party/audio.cpp` advances to a new upstream commit SHA
- **THEN** both `AUDIOCPP_SHA` and `NATIVE_HASH` miss, triggering desktop CMake `audio.cpp` builds (`windows-x64`, `linux-x64`, `macos-arm64`), while mobile targets (`android-arm64`, `ios-arm64`) rebuild `onas-core` without `audio.cpp`
