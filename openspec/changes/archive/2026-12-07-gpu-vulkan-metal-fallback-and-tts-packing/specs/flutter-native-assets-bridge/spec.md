# Spec Delta: flutter-native-assets-bridge

## MODIFIED Requirements

### Requirement: Native Assets compilation and prebuilt engine bundling
The Flutter build hook SHALL compile `crates/onas-core` for the active target OS/architecture and bundle the prebuilt `audiocpp` dynamic library alongside it without invoking a full CMake build of `audio.cpp` from source, resolving GPU-enabled prebuilts (Vulkan for Windows/Linux/Android `android-29+`, Metal for macOS/iOS) with fallback to CPU prebuilt directories when GPU builds are absent or overridden via `AUDIOCPP_BIN_DIR`.

#### Scenario: Windows build bundles onas_core and audiocpp.dll
- **WHEN** the Flutter app is built or run on Windows x64
- **THEN** the Native Assets build hook compiles `onas_core.dll` and emits `audiocpp.dll` (preferring a Vulkan-enabled prebuilt directory when available, otherwise CPU) as a bundled code asset in the application output directory

#### Scenario: Android arm64 build bundles Vulkan-enabled libaudiocpp.so with minSdk 29
- **WHEN** the Flutter app is built for Android `arm64-v8a`
- **THEN** `build.gradle.kts` targets `minSdk = 29` (`android-29`) and the build hook bundles `libaudiocpp.so`, `libc++_shared.so`, and `libomp.so` from the Vulkan prebuilt directory when present

#### Scenario: Missing prebuilt audiocpp library fails fast
- **WHEN** the configured prebuilt `audiocpp` binary directory does not contain the expected library for the target platform
- **THEN** the build hook fails with an actionable error naming the expected path and environment override (`AUDIOCPP_BIN_DIR`)
