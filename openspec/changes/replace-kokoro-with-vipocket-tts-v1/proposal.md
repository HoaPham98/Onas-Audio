# Proposal

## Why

Onas Audio currently bundles two experimental Vietnamese Kokoro ONNX engines (`KokoroViWeb` at ~78.8 MB and `KokoroViLite` at ~8.8 MB) that rely on custom Rust G2P adaptation (`kokoro_g2p.rs`), separate voice pack `.bin` files, manual local staging scripts (`scripts/stage_kokoro_local.py`), and Kokoro-specific duration/silence trimming (`kokoro_onnx.rs`). Replacing both Kokoro variants with **`mahpaoh/ViPocket-TTS-v1`** (`vipocket_tts_v1_fp16.onnx`, 20.22 MB MB-iSTFT-VITS, 24 kHz bilingual Vietnamese–English, RTF ~0.026 on 4-thread CPU) provides a single, smaller, faster, and higher-quality bilingual on-device engine backed by the official `vipocket-phonemizer` Rust crate, automatic Hugging Face asset download, and UI-configurable synthesis `scales`.

## What Changes

- **Remove both Kokoro ONNX engines & staging**:
  - **BREAKING**: Remove `KokoroViWeb` and `KokoroViLite` from `LocalTtsEngineKind`, delete `crates/onas-core/src/kokoro_g2p.rs` and `crates/onas-core/src/kokoro_onnx.rs`, and remove `scripts/stage_kokoro_local.py` and `assets/kokoro/` references.
  - Keep the existing `ort` (`load-dynamic`) dependency and ONNX Runtime packaging (`onnxruntime.dll` in `apps/onas_app/hook/build.dart` on Windows and `onnxruntime-android:1.22.0` in `apps/onas_app/android/app/build.gradle.kts` on Android).
- **Add `ViPocketV1` ONNX engine in `onas-core` (`crates/onas-core`)**:
  - Add `vipocket-phonemizer` (`https://github.com/HoaPham98/vipocket-phonemizer`) to `Cargo.toml`, reusing the existing `sea_g2p.bin` (`v0.11.0`) dictionary already managed for `VieNeu-TTS v3 Turbo`.
  - Add `crates/onas-core/src/vipocket_onnx.rs` implementing `ViPocketV1` inference (`onnx/vipocket_tts_v1_fp16.onnx`, 24,000 Hz mono PCM) with inputs `input` (`int64`), `input_lengths` (`int64`), and `scales` (`float32[3]` = `[noise_scale, length_scale, noise_scale_w]`), chunk crossfade, and atomic WAV synthesis.
  - Update `LocalTtsEngineKind` (`VieNeuV3Turbo`, `ViPocketV1`), `EngineStatus`, and FRB v2 APIs (`api.rs`, `engine.rs`) to accept configurable `ViPocketScales` (`noise_scale = 0.667`, `length_scale = 1.0`, `noise_scale_w = 0.45` by default).
- **Automatic asset download & shared `sea_g2p.bin` (`TtsAssetManager`)**:
  - Extend `TtsAssetManager` (`apps/onas_app/lib/services/tts_asset_manager.dart`) to automatically download and SHA-256 verify `vipocket_tts_v1_fp16.onnx` (21,201,948 bytes, SHA-256 `3842a6720ca1b8c25627ed8d0dc0d66bbdedc4c1658ac8fadda8429dca762cee`) alongside the shared `g2p/sea_g2p.bin` on Windows and Android.
- **Flutter UI, settings migration, and WAV cache (`apps/onas_app`)**:
  - Update `VoicesEngineScreen`, `AudiobookRepository` (`AppSettings`), `TtsController`, `SpeechService`, and `SynthesisScheduler` to expose `ViPocket-TTS v1` instead of the two Kokoro options, persist `noise_scale`, `length_scale`, and `noise_scale_w` sliders/controls (with a Reset to Recommended Defaults action), and safely migrate any persisted `kokoroViWeb`/`kokoroViLite` settings.
  - Namespace `AudioCacheManager` `voiceId` for `ViPocketV1` (including active `scales` in the cache key or invalidating cleanly so tuned parameters take effect on re-synthesis) and pass `sampleRate = 24000` to silence/chapter-merge WAV utilities.

## Capabilities

### New Capabilities
<!-- None: replaces the two Kokoro local ONNX engines within existing local TTS and asset management capabilities. -->

### Modified Capabilities
- `local-tts-streaming`: Replace `KokoroViWeb` and `KokoroViLite` in `LocalTtsEngineKind` with `ViPocketV1` (`vipocket-phonemizer` + `vipocket_tts_v1_fp16.onnx` via `ort` on Windows and Android), and support configurable `scales` (`noise_scale`, `length_scale`, `noise_scale_w` defaulting to `0.667`, `1.0`, `0.45`).
- `tts-asset-management`: Replace manual Kokoro asset staging with automatic resumable SHA-256-verified download of `vipocket_tts_v1_fp16.onnx` (reusing `sea_g2p.bin`), legacy Kokoro setting migration in `AppSettings`, and UI-configurable `ViPocketV1` `scales` persistence + WAV cache namespacing.

## Impact

- **OKF References & Architecture / C ABI Impact**:
  - Aligned with `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, and `knowledge/devops/cicd-native-assets.md`.
  - `third_party/audio.cpp` and the `audio.cpp` C ABI (`>= 0.5.0`) are **not affected** (`VieNeu-TTS v3 Turbo` continues to run unchanged across all platforms).
  - `apps/onas_app/hook/build.dart` and Android Gradle ONNX Runtime packaging are **not structurally affected** (existing `onnxruntime.dll` and `onnxruntime-android:1.22.0` bundling are reused as-is).
  - The FRB v2 Rust-to-Dart API (`crates/onas-core/src/api.rs` and generated Dart/Rust bindings) is updated to replace `KokoroViWeb`/`KokoroViLite` with `ViPocketV1` and add `ViPocketScales`, requiring FRB codegen regeneration.
- **Affected Code & Files**:
  - Rust: `crates/onas-core/Cargo.toml`, `crates/onas-core/src/{api.rs,engine.rs,lib.rs,frb_generated.rs}`, remove `kokoro_g2p.rs` & `kokoro_onnx.rs`, add `vipocket_onnx.rs`.
  - Flutter: `apps/onas_app/lib/services/{speech_service.dart,tts_asset_manager.dart,synthesis_scheduler.dart}`, `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/controllers/{tts_controller.dart,chapter_playback_coordinator.dart}`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, `apps/onas_app/lib/src/rust/*`, and unit/widget tests + mockito mocks.
  - Scripts/Staging: remove `scripts/stage_kokoro_local.py`.
- **Dependencies**: Replaces custom Kokoro G2P with `vipocket-phonemizer` crate (`https://github.com/HoaPham98/vipocket-phonemizer`); keeps `ort = "2.0.0-rc.10"` (`load-dynamic`) on Windows and Android.
