# Tasks

## 1. Verify ViPocket FP32 Model Metadata

- [x] 1.1 Fetch and verify exact byte size (`expectedBytes`) and SHA-256 digest of `onnx/vipocket_tts_v1_fp32.onnx` from Hugging Face `mahpaoh/ViPocket-TTS-v1` (verified via HTTP `HEAD`/LFS metadata or downloaded file hash).

## 2. Rust Core Desktop/Mobile Split & 5-Platform ONNX Runtime (`crates/onas-core`)

- [x] 2.1 Update `crates/onas-core/Cargo.toml` and `crates/onas-core/build.rs` so `sea-g2p-rs` and `audiocpp` static/dynamic linking (`AUDIOCPP_BIN_DIR`) are compiled ONLY on desktop targets (`cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))`), while `ort = "2.0.0-rc.10"` uses `load-dynamic` on `windows`, `linux`, `macos`, and `android`, and static `system` linking (with `Foundation`/`Accelerate`/`c++` frameworks) on `ios`; verify `cargo check --manifest-path crates/onas-core/Cargo.toml` passes on host.
- [x] 2.2 Gate `ffi`, `g2p`, and `VieNeuV3Turbo` asset/worker code in `crates/onas-core/src/{lib.rs,engine.rs}` behind desktop `cfg`, reject `VieNeuV3Turbo` on mobile with a descriptive unsupported-platform error, and select `models/vipocket_tts_v1_fp32.onnx` on desktop vs `models/vipocket_tts_v1_fp16.onnx` on mobile in `check_vipocket_assets` and `init_vipocket_session`.
- [x] 2.3 Extend `crates/onas-core/src/vipocket_onnx.rs` to support dynamic `ort` resolution on `windows`, `linux`, `macos`, and `android` and static `ort` initialization on `ios`.
- [x] 2.4 Update/add Rust unit tests in `crates/onas-core` covering desktop vs mobile ViPocket model filename selection and platform checks, and verify `cargo test --manifest-path crates/onas-core/Cargo.toml` passes.

## 3. Remove Online/Remote OpenAI TTS (`apps/onas_app`)

- [x] 3.1 Delete `apps/onas_app/lib/services/openai_remote_tts_client.dart` and remove `TtsProviderMode`, `RemoteTtsConfig`, `RemoteVoiceOption`, and remote settings getters/setters from `apps/onas_app/lib/data/audiobook_repository.dart` while harmlessly ignoring any legacy remote rows in `AppSettings`.
- [x] 3.2 Remove all remote provider fields, callbacks, discovery methods, and `isRemoteMode` branches from `apps/onas_app/lib/services/synthesis_scheduler.dart`, `apps/onas_app/lib/controllers/{tts_controller.dart,chapter_playback_coordinator.dart,player_controller.dart,prerender_queue_controller.dart}`.
- [x] 3.3 Remove `_TtsProviderCard`, `_RemoteOpenAiConfigCard`, and remote mode/banner branches from `apps/onas_app/lib/screens/{voices_engine_screen.dart,poc_home_screen.dart}` and update unit/widget tests to remove remote TTS test cases and mocks; verify `dart analyze` and `flutter test` (`BypassSandbox: true` on Windows) pass.

## 4. Platform TTS Policy, FP16/FP32 Assets & UI Gating (`apps/onas_app`)

- [x] 4.1 Update `TtsAssetManifest` and `TtsAssetManager` in `apps/onas_app/lib/services/tts_asset_manager.dart` to select `vipocket_tts_v1_fp32.onnx` (using verified size & SHA-256 from Task 1.1) on desktop (`windows`, `linux`, `macos`) and `vipocket_tts_v1_fp16.onnx` on mobile (`android`, `ios`), alongside shared `g2p/sea_g2p.bin`.
- [x] 4.2 Enforce platform policy in `AudiobookRepository` and `TtsController`: coerce persisted `vieNeuV3Turbo` or legacy Kokoro engine settings to `viPocketV1` on mobile (`android`, `ios`), preserve both `vieNeuV3Turbo` and `viPocketV1` on desktop, and auto-initialize the active local engine on launch when its assets are ready.
- [x] 4.3 Update `VoicesEngineScreen` (and `PocHomeScreen` status chips if applicable) to show only `ViPocket-TTS v1` (+ `scales` controls) on mobile while hiding `VieNeu-TTS v3 Turbo` and CPU/GPU compute backend selection, and show both `VieNeu-TTS v3 Turbo` and `ViPocket-TTS v1` on desktop; verify accessibility with `flutter_a11y_agent` on updated screens.
- [x] 4.4 Add/update Dart unit & widget tests (with `mockito` mocks) covering mobile `viPocketV1`-only coercion, desktop dual-engine switching, FP16 vs FP32 `TtsAssetManifest` entries, and mobile vs desktop `VoicesEngineScreen` rendering; verify `dart analyze` and `flutter test` (`BypassSandbox: true` on Windows) pass with zero errors.

## 5. Native Assets Hook, 5-Platform CI/CD & OKF Docs

- [x] 5.1 Update `apps/onas_app/hook/build.dart` to bundle `audiocpp` and ONNX Runtime (`onnxruntime.dll`, `libonnxruntime.so`, `libonnxruntime.dylib`) only on desktop (`OS.windows`, `OS.linux`, `OS.macOS`), and bundle only `onas_core` on mobile (`OS.android`, `OS.iOS`) without requiring `AUDIOCPP_BIN_DIR`, `libaudiocpp.*`, `libc++_shared.so`, or `libomp.so`.
- [x] 5.2 Update `.github/workflows/native-bundle.yml` to build all 5 targets (`windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`), scoping `audio.cpp` CMake builds/caches to desktop targets only and bundling ONNX Runtime 1.22.0 for desktop (`native-out/`) + static `onnxruntime-c` linking for `ios-arm64` (fixing missing `onnxruntime.dll` in `windows-x64`).
- [x] 5.3 Update `.github/workflows/app-ci-release.yml` to fix `build-android` `ONAS_PREBUILT_DIR` (`apps/onas_app/.dart_tool/onas_prebuilt`), add `build-linux` (`Onas-Audio-<version>-linux-x64.tar.gz`) and `build-macos` (`Onas-Audio-<version>-macos-arm64.zip`) jobs, and update `publish-release` to attach all 5 platform artifacts + `SHA256SUMS.txt`.
- [x] 5.4 Update `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/devops/cicd-native-assets.md`, and `knowledge/log.md` to document the offline-only platform TTS policy and 5-platform native pipeline, then run `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze`, and `flutter test` (`BypassSandbox: true`) as final verification.
