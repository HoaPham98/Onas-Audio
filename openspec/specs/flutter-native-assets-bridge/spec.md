# flutter-native-assets-bridge Specification

## Purpose

Builds and bundles the stateless Rust speech/audio engine together with the prebuilt `audio.cpp` shared library via Dart Native Assets, exposing typed async commands and status/telemetry streams to Flutter.

## Requirements

### Requirement: Native Assets compilation and prebuilt engine bundling
The Flutter build hook SHALL bundle the native speech/audio engine and prebuilt `audiocpp` binaries without invoking a CMake source build of `audio.cpp`: compiling `crates/onas-core` against resolved `audiocpp` binaries by default, bundling prebuilt binaries directly without Cargo when `ONAS_PREBUILT_DIR` is set, emitting a single static-linked Rust dynamic library on iOS, and skipping native bundling when `ONAS_SKIP_NATIVE_BUILD=1`.

#### Scenario: Windows build bundles onas_core and audiocpp.dll
- **WHEN** the Flutter app is built or run on Windows x64
- **THEN** the Native Assets build hook compiles `onas_core.dll` and emits `audiocpp.dll` as a bundled code asset in the application output directory

#### Scenario: Android arm64 build bundles Vulkan-enabled libaudiocpp.so with minSdk 29
- **WHEN** the Flutter app is built for Android `arm64-v8a`
- **THEN** `build.gradle.kts` targets `minSdk = 29` (`android-29`) and the build hook bundles `libaudiocpp.so`, `libc++_shared.so`, and `libomp.so` from the Vulkan prebuilt directory when present

#### Scenario: Missing prebuilt audiocpp library fails fast
- **WHEN** the configured prebuilt `audiocpp` binary directory does not contain the expected library for the target platform
- **THEN** the build hook fails with an actionable error naming the expected path and environment override (`AUDIOCPP_BIN_DIR`)

#### Scenario: Prebuilt bundle mode skips Cargo compilation
- **WHEN** `ONAS_PREBUILT_DIR` is set to a directory containing prebuilt `onas_core` and target runtime binaries
- **THEN** the build hook emits the prebuilt Rust engine under the Dart bridge code-asset identifier alongside any required dynamic `audiocpp` / runtime libraries without invoking Cargo or requiring a Rust toolchain

#### Scenario: Mocked test mode skips native asset bundling
- **WHEN** `ONAS_SKIP_NATIVE_BUILD=1` is set during mocked Dart/Flutter test execution
- **THEN** the build hook returns cleanly without compiling Rust or requiring platform native binaries

#### Scenario: iOS build bundles single static-linked Rust engine asset
- **WHEN** the Flutter app targets `ios` arm64 with static-linked `libaudiocpp.a`
- **THEN** the Rust crate links `audiocpp` statically with `c++`, `Metal`, `Foundation`, and `Accelerate`, and the build hook emits only the bundled `libonas_core.dylib` asset without expecting a loose `libaudiocpp.dylib`

### Requirement: Typed Rust-to-Dart bridge commands and streams
The bridge SHALL expose typed asynchronous functions to Dart for `defaultAssetRoot`, `checkAssets`, `initEngine`, `speak`, `stop`, `getStatus`, and real-time `Stream`s for engine status transitions and streaming synthesis metrics.

#### Scenario: Initialize warm engine from Dart
- **WHEN** Dart invokes `initEngine` with a valid asset root and thread count
- **THEN** the Rust core loads the model, G2P dictionary, and audio output device once, emits status updates, and resolves with the ready `EngineStatus`

#### Scenario: Stream live metrics during synthesis
- **WHEN** Dart subscribes to the metrics stream and invokes `speak`
- **THEN** the bridge delivers incremental `StreamingMetricsEvent` snapshots (`ttfaMs`, `frames`, `audioDurationS`, `elapsedS`, `rtf`, `underruns`, `phonemesPreview`) as each 80 ms frame is emitted until completion or stop

#### Scenario: Stop immediately flushes audio output
- **WHEN** Dart invokes `stop` while synthesis is speaking
- **THEN** the Rust core triggers the lock-free audio stop handle immediately to silence playback and transitions status cleanly back to ready once the worker settles

### Requirement: Two-tier deterministic native artifact pipeline
The CI/CD pipeline SHALL resolve native inputs from the pinned `third_party/audio.cpp` submodule, compute deterministic cross-platform `AUDIOCPP_SHA` and `NATIVE_HASH` keys, publish verified native bundles for `windows-x64` (Vulkan), `android-arm64` (Vulkan), and `ios-arm64` (Metal) to durable release storage, and rebuild only the layer whose hash misses.

#### Scenario: Dart-only UI release reuses prebuilt native bundle
- **WHEN** a pull request or release changes only Dart/Flutter or asset files without changing `crates/onas-core/**`, `Cargo.lock`, `frb_generated.dart`, or the `third_party/audio.cpp` commit
- **THEN** `NATIVE_HASH` matches an existing release artifact, CI skips Rust/C++ compilation and recursive submodule checkout, and Flutter builds download and verify the prebuilt bundle into `ONAS_PREBUILT_DIR`

#### Scenario: Rust-only change reuses cached audiocpp C++ build
- **WHEN** Rust code under `crates/onas-core/**` changes while `third_party/audio.cpp` remains at the same commit SHA
- **THEN** `AUDIOCPP_SHA` matches the cached C++ binary archive, Tier 1 restores `audiocpp` without running CMake or Vulkan shader compilation, recompiles `onas_core`, and publishes a new `NATIVE_HASH` bundle

#### Scenario: Submodule bump rebuilds both C++ and Rust artifacts
- **WHEN** `third_party/audio.cpp` advances to a new upstream commit SHA
- **THEN** both `AUDIOCPP_SHA` and `NATIVE_HASH` miss, triggering CMake native compilation (`GGML_VULKAN=ON` on Windows/Android, `GGML_METAL=ON` static on iOS) followed by Rust compilation and updated release publication
