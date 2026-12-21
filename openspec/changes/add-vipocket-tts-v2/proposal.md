# Proposal

## Why

`mahpaoh/ViPocket-TTS-v2` introduces a multi-speaker **Matcha-TTS (4-step OT-CFM) + Vocos-512** model fused into a single end-to-end ONNX graph with two built-in Vietnamese/English voices (**Ngọc Huyền** `sid=0` and **Thiền Tâm Đức** `sid=1`). Adding `ViPocketV2` alongside `ViPocketV1` lets users and developers A/B-verify v2 directly against v1 on both desktop and mobile using the same app, phonemizer, and `sea_g2p.bin` dictionary—while locking `length_scale` per engine/voice so each speaker plays at its calibrated speed without manual drift.

## What Changes

- Add `LocalTtsEngineKind::ViPocketV2` (`24 kHz` mono) alongside `ViPocketV1` and `VieNeuV3Turbo` across `crates/onas-core` (`engine.rs`, `vipocket_onnx.rs`, `api.rs`) and regenerate `flutter_rust_bridge` v2 bindings.
- Extend `ViPocketOnnxSession` to accept an optional speaker ID (`sid: Option<i64>`): v1 runs with 3 inputs (`input`, `input_lengths`, `scales`); v2 runs with 4 inputs (`input`, `input_lengths`, `sid`, `scales`) into the same fused ONNX graph and `output` waveform contract.
- Support the two embedded `ViPocket-TTS-v2` voices inside `LocalTtsEngineKind::ViPocketV2`:
  - `ngoc_huyen` (`sid = 0`, fixed `length_scale = 1.00`)
  - `thien_tam_duc` (`sid = 1`, fixed `length_scale = 0.85`)
- Reuse the already-pinned `vipocket-phonemizer` (`v0.4.0`) crate and shared `sea_g2p.bin` dictionary (`resolve_sea_g2p_path`); no changes to phonemization, vocab (`vipocket-v1`, 84 tokens), or `audio.cpp` C ABI.
- Add `ViPocket-TTS-v2` ONNX asset descriptors to `TtsAssetManifest` and `check_assets_for_engine`:
  - Desktop (`windows` / `linux` / `macos`): `onnx/vipocket_tts_v2_fp32.onnx` (FP32 full reference)
  - Mobile (`android` / `ios`): `onnx/vipocket_tts_v2_fp16.onnx` (weight-FP16)
- Lock `length_scale` for **both** `ViPocketV1` and `ViPocketV2`:
  - Remove the user-editable `length_scale` slider from `VoicesEngineScreen` (keeping `noise_scale` and `noise_scale_w` editable).
  - Resolve `length_scale` internally by engine/voice (`ViPocketV1` = `1.00`, `ViPocketV2/ngoc_huyen` = `1.00`, `ViPocketV2/thien_tam_duc` = `0.85`).
- Allow switching between `ViPocketV1` and `ViPocketV2` on **both mobile and desktop** (mobile continues to exclude/disallow `VieNeuV3Turbo`).
- Separate local WAV cache keys by engine, voice, and effective scales (`vipocket_v2:<voice_id>:n..._l..._w...` vs `vipocket_v1:n..._l..._w...`).
- **No `audio.cpp` C ABI or `hook/build.dart` changes**; existing `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md` boundaries remain unchanged.

## Capabilities

### New Capabilities
- *(none)*

### Modified Capabilities
- `local-tts-streaming`: Add `ViPocketV2` engine variant with optional `sid` ONNX tensor input, two built-in voices (`ngoc_huyen` `sid=0`, `thien_tam_duc` `sid=1`), locked per-voice/per-engine `length_scale`, mobile v1/v2 engine switching, and isolated cache keying.
- `tts-asset-management`: Add platform-selected `ViPocket-TTS-v2` ONNX asset entries (`vipocket_tts_v2_fp32.onnx` on desktop, `vipocket_tts_v2_fp16.onnx` on mobile) sharing `sea_g2p.bin` alongside v1 assets so both versions can coexist on disk for side-by-side verification.

## Impact

- **Rust (`crates/onas-core`)**:
  - `src/vipocket_onnx.rs`: Optional `sid: Option<i64>` input tensor on `ViPocketOnnxSession::synthesize_chunks_to_wav`, plus fixed `length_scale` enforcement.
  - `src/engine.rs`: `LocalTtsEngineKind::ViPocketV2`, `VIPOCKET_V2_FP32_MODEL_FILE` / `VIPOCKET_V2_FP16_MODEL_FILE`, voice-to-`(sid, default_length_scale)` mapping, `check_vipocket_v2_assets`, `init_engine_with_options` handling.
  - `src/api.rs` & generated FRB bindings (`apps/onas_app/lib/src/rust/**`): Expose `LocalTtsEngineKind.viPocketV2`.
- **Flutter (`apps/onas_app`)**:
  - `lib/services/tts_asset_manager.dart`: `viPocketV2Fp16ModelEntry`, `viPocketV2Fp32ModelEntry`, `entriesForEngine(LocalTtsEngineKind.viPocketV2)`.
  - `lib/controllers/tts_controller.dart`: Allow `viPocketV1` and `viPocketV2` on mobile, add `ViPocketV2` voice list, lock `length_scale` per engine/voice (ignore persisted/user overrides for `length_scale`), update `effectiveLocalCacheVoiceId`.
  - `lib/screens/voices_engine_screen.dart`: Add `ViPocket-TTS v2 (24 kHz)` engine chip, voice selector for `ViPocketV2`'s 2 voices, show parameter controls for both v1 and v2 **without** the `length_scale` slider.
- **Knowledge Base / OKF**: Consulted `knowledge/index.md`, `knowledge/architecture/monorepo-flutter-rust.md` (referenced in design), `knowledge/engine/vieneu-v3-turbo-capi.md` (unaffected), and `knowledge/devops/cicd-native-assets.md` (unaffected).
