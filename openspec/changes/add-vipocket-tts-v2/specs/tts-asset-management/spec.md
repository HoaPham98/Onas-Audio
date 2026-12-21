## ADDED Requirements

### Requirement: Platform-selected ViPocket-TTS v2 ONNX asset resolution and verification
The asset manager and native `check_assets_for_engine` SHALL support `LocalTtsEngineKind::ViPocketV2` alongside `ViPocketV1` and `VieNeuV3Turbo`, selecting the full FP32 ONNX model (`models/vipocket_tts_v2_fp32.onnx`) on desktop platforms (`windows`, `linux`, `macos`) and the weight-FP16 ONNX model (`models/vipocket_tts_v2_fp16.onnx`) on mobile platforms (`android`, `ios`), while sharing the existing `g2p/sea_g2p.bin` dictionary.

#### Scenario: Checking ViPocket-TTS v2 assets on desktop
- **WHEN** asset readiness is checked for `ViPocketV2` on Windows, Linux, or macOS
- **THEN** it checks `models/vipocket_tts_v2_fp32.onnx` and `g2p/sea_g2p.bin` without requiring `vipocket_tts_v1_*.onnx`

#### Scenario: Checking ViPocket-TTS v2 assets on mobile
- **WHEN** asset readiness is checked for `ViPocketV2` on Android or iOS
- **THEN** it checks `models/vipocket_tts_v2_fp16.onnx` and `g2p/sea_g2p.bin` without requiring `vipocket_tts_v1_*.onnx`

#### Scenario: ViPocket v1 and v2 assets coexist on disk
- **WHEN** a user has downloaded both `ViPocketV1` and `ViPocketV2` ONNX models
- **THEN** both models share the single `g2p/sea_g2p.bin` file and deleting or re-verifying one engine's model does not remove the other engine's model file
