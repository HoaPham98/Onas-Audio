# Proposal

## Why

Onas is strictly an offline, on-device Vietnamese/English audiobook application. The existing OpenAI-compatible online TTS mode (`openai-remote-tts-streaming`) was a temporary workaround that introduces network/endpoint UI, scheduler branching, and settings state outside product scope. At the same time, bundling `third_party/audio.cpp` (`VieNeu-TTS v3 Turbo` GGUF + Vulkan/Metal GPU shaders) on mobile bloats APK/IPA binaries and CI build times now that `ViPocket-TTS v1` provides lightweight, fast bilingual on-device synthesis, while desktop platforms (`windows`, `linux`, `macos`) can run both `VieNeu-TTS v3 Turbo` and the full-precision `ViPocket-TTS v1` (`vipocket_tts_v1_fp32.onnx`) model.

## What Changes

- **Remove Online/Remote OpenAI TTS (`BREAKING`)**:
  - Delete `apps/onas_app/lib/services/openai_remote_tts_client.dart` and remove `TtsProviderMode`, `RemoteTtsConfig`, `RemoteVoiceOption`, remote discovery/streaming logic, and remote UI cards (`_TtsProviderCard`, `_RemoteOpenAiConfigCard`).
  - Remove all `isRemoteMode` and remote provider branches across `TtsController`, `SynthesisScheduler`, `ChapterPlaybackCoordinator`, `PlayerController`, `PreRenderQueueController`, `AudiobookRepository` (`PersistedAppSettings`), `VoicesEngineScreen`, and `PocHomeScreen`.
  - Safely ignore any legacy remote settings keys persisted in `AppSettings` so existing installations upgrade without migration errors.
- **Mobile (`android`, `ios`): `ViPocket-TTS v1` (FP16) Only, No `audio.cpp` (`BREAKING`)**:
  - Gate `audio.cpp` C ABI linking (`build.rs`, `ffi.rs`), `g2p.rs` / `sea-g2p-rs`, and `VieNeuV3Turbo` synthesis paths in `crates/onas-core` behind Desktop-only `#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]`.
  - Mobile builds compile and bundle ONLY `onas_core` + ONNX Runtime 1.22.0 (`onnxruntime-android:1.22.0` via Gradle on Android; static `onnxruntime-c` iOS XCFramework linked into `libonas_core.dylib` on iOS), eliminating `libaudiocpp.so`, `libc++_shared.so`, `libomp.so`, and `libaudiocpp.a` from mobile targets.
  - Mobile runtime rejects `VieNeuV3Turbo` initialization requests cleanly, hides `VieNeu-TTS v3 Turbo` and CPU/GPU compute backend selection in `VoicesEngineScreen`, and coerces any persisted `vieNeuV3Turbo` setting in `AppSettings` to `viPocketV1`.
- **Desktop (`windows`, `linux`, `macos`): `VieNeu-TTS v3 Turbo` + `ViPocket-TTS v1` (FP32)**:
  - Desktop retains `VieNeu-TTS v3 Turbo` (`audio.cpp`) alongside `ViPocket-TTS v1`, using the original full-precision `onnx/vipocket_tts_v1_fp32.onnx` model from `mahpaoh/ViPocket-TTS-v1` (while mobile uses `onnx/vipocket_tts_v1_fp16.onnx`).
  - Enable `ort` across all 5 OS targets (`load-dynamic` on `windows`, `linux`, `macos`, `android`; static `system` linking on `ios`) and extend `apps/onas_app/hook/build.dart` to bundle `onnxruntime.dll`, `libonnxruntime.so`, and `libonnxruntime.dylib` on desktop.
- **Complete 5-Platform Native & Release CI/CD**:
  - Expand `.github/workflows/native-bundle.yml` to build all 5 targets (`windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`), building `audio.cpp` only for the 3 desktop targets and packaging ONNX Runtime 1.22.0 for desktop + iOS static linking.
  - Fix existing CI packaging gaps: include `onnxruntime.dll` in the Windows `native-out/` bundle and fix the Android `ONAS_PREBUILT_DIR` directory mismatch in `.github/workflows/app-ci-release.yml`.
  - Add `build-linux` and `build-macos` release jobs and include all 5 platform artifacts + `SHA256SUMS.txt` in tag-driven GitHub Releases.

## Capabilities

### New Capabilities
<!-- None: consolidates platform TTS availability and removes online TTS within existing capabilities. -->

### Modified Capabilities
- `openai-remote-tts-streaming`: **BREAKING** — Remove all requirements for OpenAI-compatible remote TTS mode, URL normalization, remote discovery, remote PCM streaming, and remote cache namespacing.
- `local-tts-streaming`: Scope `VieNeuV3Turbo` (`audio.cpp` + `sea-g2p-rs`) exclusively to desktop (`windows`, `linux`, `macos`), enable `ViPocketV1` (`ort` + `vipocket-phonemizer`) across all 5 platforms using FP16 on mobile (`android`, `ios`) and FP32 (`vipocket_tts_v1_fp32.onnx`) on desktop, and reject `VieNeuV3Turbo` on mobile.
- `tts-asset-management`: Select `vipocket_tts_v1_fp16.onnx` on mobile and `vipocket_tts_v1_fp32.onnx` on desktop alongside shared `sea_g2p.bin`, remove `TtsProviderMode.remoteOpenAi` startup/UI gating (always offline local), and migrate legacy mobile `vieNeuV3Turbo` / remote settings to `viPocketV1`.
- `flutter-native-assets-bridge`: Remove `audio.cpp` (and `libc++_shared.so` / `libomp.so` / `libaudiocpp.a`) linking and bundling from Android and iOS, add desktop ONNX Runtime bundling (`windows`, `linux`, `macos`) and iOS static `onnxruntime-c` linking, and expand the two-tier native CI matrix to all 5 targets.
- `release-packaging-and-publish`: Bundle `onnxruntime.dll` in Windows release packages, fix Android `ONAS_PREBUILT_DIR` staging without `libaudiocpp.so`, and add Linux (`x64`) and macOS (`arm64`) release packaging and publishing.

## Impact

- **OKF References & Architecture / C ABI Impact**:
  - References `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, and `knowledge/devops/cicd-native-assets.md`.
  - The `third_party/audio.cpp` C ABI (`>= 0.5.0`) contract is **unchanged** on desktop (`windows`, `linux`, `macos`), while `audio.cpp` compilation and linkage are **removed** from mobile (`android`, `ios`).
  - Application architecture becomes strictly offline-only (`OpenAiRemoteTtsClient` and `TtsProviderMode` removed), and `crates/onas-core` requires ONNX Runtime 1.22.0 linking across all 5 platforms (`load-dynamic` on desktop + Android, static `system` linking on iOS).
- **Affected Code & Files**:
  - Rust: `crates/onas-core/Cargo.toml`, `crates/onas-core/build.rs`, `crates/onas-core/src/{lib.rs,api.rs,engine.rs,ffi.rs,g2p.rs,vipocket_onnx.rs}`.
  - Flutter/Dart: Delete `apps/onas_app/lib/services/openai_remote_tts_client.dart`; update `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/services/{synthesis_scheduler.dart,tts_asset_manager.dart,speech_service.dart}`, `apps/onas_app/lib/controllers/{tts_controller.dart,chapter_playback_coordinator.dart,player_controller.dart,prerender_queue_controller.dart}`, `apps/onas_app/lib/screens/{voices_engine_screen.dart,poc_home_screen.dart}`, `apps/onas_app/hook/build.dart`, and unit/widget tests + mockito mocks.
  - CI/CD & Docs: `.github/workflows/{native-bundle.yml,app-ci-release.yml}`, `scripts/native_hash.py` (if needed for Linux/macOS cache inputs), and `knowledge/` docs on apply/archive.
