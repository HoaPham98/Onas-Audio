# flutter-native-assets-bridge Specification

## Purpose

Builds and bundles the stateless Rust speech/audio engine together with the prebuilt `audio.cpp` shared library via Dart Native Assets, exposing typed async commands and status/telemetry streams to Flutter.

## Requirements

### Requirement: Native Assets compilation and prebuilt engine bundling
The Flutter build hook SHALL compile `crates/onas-core` for the active target OS/architecture and bundle the prebuilt `audiocpp` dynamic library alongside it without invoking a full CMake build of `audio.cpp` from source.

#### Scenario: Windows build bundles onas_core and audiocpp.dll
- **WHEN** the Flutter app is built or run on Windows x64
- **THEN** the Native Assets build hook compiles `onas_core.dll` and emits `audiocpp.dll` as a bundled code asset in the application output directory

#### Scenario: Missing prebuilt audiocpp library fails fast
- **WHEN** the configured prebuilt `audiocpp` binary directory does not contain the expected library for the target platform
- **THEN** the build hook fails with an actionable error naming the expected path and environment override (`AUDIOCPP_BIN_DIR`)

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
