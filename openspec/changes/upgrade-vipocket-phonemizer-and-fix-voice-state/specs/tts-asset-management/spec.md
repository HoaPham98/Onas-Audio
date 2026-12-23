## ADDED Requirements

### Requirement: Platform-scoped per-engine ViPocket asset deletion and validation
Deleting downloaded assets for `ViPocketV1` or `ViPocketV2` SHALL remove only that engine's platform-specific ONNX model file (`fp32` on desktop, `fp16` on mobile) while preserving the shared `g2p/sea_g2p.bin` dictionary and other engines' model files. Post-download asset validation SHALL pass a valid voice ID for the target engine.

#### Scenario: Deleting ViPocket-TTS v1 on desktop removes only the FP32 v1 model
- **WHEN** `deleteDownloadedAssets` is called for `ViPocketV1` on a desktop platform where `vipocket_tts_v1_fp32.onnx`, `vipocket_tts_v2_fp32.onnx`, and `g2p/sea_g2p.bin` exist
- **THEN** only `models/vipocket_tts_v1_fp32.onnx` is deleted while `vipocket_tts_v2_fp32.onnx` and `g2p/sea_g2p.bin` remain intact

#### Scenario: Deleting ViPocket-TTS v2 preserves ViPocket v1, VieNeu, and sea_g2p.bin
- **WHEN** `deleteDownloadedAssets` is called for `ViPocketV2` on desktop or mobile
- **THEN** only that platform's `models/vipocket_tts_v2_*.onnx` file is deleted and the shared `g2p/`, `voices/`, and other `models/` files are preserved

#### Scenario: Post-download verification passes an engine-valid voice ID
- **WHEN** `downloadMissingAssets` finishes downloading `ViPocketV2`
- **THEN** it invokes `checkAssetsForEngine` with a valid `ViPocketV2` voice ID (`ngoc_huyen` or the supplied voice) rather than `vipocket_v1`
