# Tasks

## 1. Asset Metadata & Rust Engine (`crates/onas-core`)

- [x] 1.1 Fetch/verify exact byte sizes and SHA-256 checksums for `onnx/vipocket_tts_v2_fp16.onnx` and `onnx/vipocket_tts_v2_fp32.onnx` from `https://huggingface.co/mahpaoh/ViPocket-TTS-v2` and record them for use in `TtsAssetManifest`. (`fp16`: `46874559` bytes, sha256 `484f5e77e934a9ed531059bd743d191cf79e35786e1bc2a8b5476d09de3236d9`; `fp32`: `93291378` bytes, sha256 `396b21b25d4c5e3a62f28f8c9a5994cdef29a225c4611f83bc31d88cfed51cd6`.)
- [x] 1.2 Extend `crates/onas-core/src/vipocket_onnx.rs` so `ViPocketOnnxSession::synthesize_chunks_to_wav` accepts `speaker_id: Option<i64>` (passing `"sid"` `int64[1]` when `Some(sid)` for v2, omitting it for v1), keeping existing tokenization, crossfade, and atomic WAV writing unchanged; add unit tests covering helper/scale logic.
- [x] 1.3 Add `LocalTtsEngineKind::ViPocketV2` (`24 kHz`), `VIPOCKET_V2_FP32_MODEL_FILE` / `VIPOCKET_V2_FP16_MODEL_FILE`, `check_vipocket_v2_assets` (sharing `sea_g2p.bin` via `resolve_sea_g2p_path`), and voice mapping `(sid, fixed_length_scale)` (`ngoc_huyen` -> `(0, 1.0)`, `thien_tam_duc` -> `(1, 0.85)`, `ViPocketV1` -> `(None, 1.0)`) in `crates/onas-core/src/engine.rs`; enforce fixed `length_scale` right before synthesis.
- [x] 1.4 Add Rust unit tests in `crates/onas-core/src/engine.rs` verifying desktop/mobile v2 filename selection, `check_assets_for_engine` coexistence for v1 and v2, voice-to-`(sid, length_scale)` mapping, and invalid v2 voice handling; run `cargo test` in `crates/onas-core` and confirm all tests pass.

## 2. FRB v2 Bindings & Dart Asset Manager

- [x] 2.1 Regenerate `flutter_rust_bridge` v2 bindings in `apps/onas_app/lib/src/rust/**` so `LocalTtsEngineKind.viPocketV2` is exposed to Dart (confirm `dart analyze` reports no generated-binding errors). *(Updated unit enum codec `2 => ViPocketV2` directly in `crates/onas-core/src/frb_generated.rs` and `apps/onas_app/lib/src/rust/engine.dart` because `frb_codegen` hangs invoking `dart` inside the sandbox.)*
- [x] 2.2 Add `viPocketV2Fp16ModelEntry`, `viPocketV2Fp32ModelEntry`, and `entriesForEngine(LocalTtsEngineKind.viPocketV2)` to `apps/onas_app/lib/services/tts_asset_manager.dart` using the verified `expectedBytes` and `sha256` from task 1.1, keeping v1 and v2 assets independent while sharing `g2p/sea_g2p.bin`.
- [x] 2.3 Update/add unit tests for `TtsAssetManifest` and `TtsAssetManager` covering v2 desktop (FP32) vs mobile (FP16) selection and v1/v2 coexistence; run `flutter test` on the asset manager tests and confirm they pass.

## 3. Controller State, Locked `length_scale`, and Voices UI (`apps/onas_app`)

- [x] 3.1 Update `apps/onas_app/lib/controllers/tts_controller.dart` to allow switching between `viPocketV1` and `viPocketV2` on mobile (keeping `vieNeuV3Turbo` desktop-only), expose `availableLocalVoices` for `ViPocketV2` (`['ngoc_huyen', 'thien_tam_duc']`), lock `length_scale` per engine/voice (ignoring legacy persisted `lengthScale`), and isolate `effectiveLocalCacheVoiceId` (`vipocket_v2:<voice_id>:n..._l..._w...` vs `vipocket_v1:n..._l..._w...`).
- [x] 3.2 Update `apps/onas_app/lib/screens/voices_engine_screen.dart` to show the `ViPocket-TTS v2 (24 kHz)` chip on both mobile and desktop, display the 2-voice selector for `ViPocketV2` (`Ngọc Huyền`, `Thiền Tâm Đức`), show the parameter block for both v1 and v2, and remove the `length_scale` slider (keeping `noise_scale` and `noise_scale_w`).
- [x] 3.3 Update/add Dart unit and widget tests for `TtsController` and `VoicesEngineScreen` verifying mobile v1/v2 switching, v2 voice switching updates effective `length_scale` (`1.0` vs `0.85`), `length_scale` slider is absent for both v1 and v2, legacy `lengthScale` is ignored, and cache keys isolate v1 / v2 Ngọc Huyền / v2 Thiền Tâm Đức; run `dart analyze` and `flutter test` in `apps/onas_app` and confirm they pass.

## 4. Integration & Side-by-Side Verification

- [x] 4.1 Run end-to-end verification across `crates/onas-core` (`cargo test`) and `apps/onas_app` (`dart analyze`, `flutter test`) and verify no regressions in `ViPocketV1` or `VieNeuV3Turbo` behavior.
- [ ] 4.2 Perform a manual side-by-side synthesis check with real `vipocket_tts_v2` weights (desktop FP32 and/or mobile FP16) comparing `ViPocketV1`, `ViPocketV2` Ngọc Huyền (`sid=0`, `ls=1.0`), and `ViPocketV2` Thiền Tâm Đức (`sid=1`, `ls=0.85`), and record verified findings in `knowledge/log.md`.

## Workflow follow-up

- Archive the change after review and verification using `/opsx-archive`.
