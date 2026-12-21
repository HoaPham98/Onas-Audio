## ADDED Requirements

### Requirement: ViPocket-TTS v2 multi-speaker ONNX inference
The backend SHALL support `LocalTtsEngineKind::ViPocketV2` at 24 kHz mono using the fused Matcha-TTS (4-step OT-CFM) + Vocos-512 ONNX graph, reusing `vipocket-phonemizer` (`v0.4.0`) and `sea_g2p.bin` and passing an additional `sid` (`int64[batch]`) speaker ID input tensor alongside `input`, `input_lengths`, and `scales`.

#### Scenario: Synthesizing with ViPocket-TTS v2 Ngọc Huyền
- **WHEN** `init_engine_with_options` initializes `ViPocketV2` with voice `ngoc_huyen` and synthesis runs
- **THEN** the ONNX session receives `sid = [0]` (`int64[1]`) and `length_scale = 1.0`, returning 24 kHz mono PCM waveform output

#### Scenario: Synthesizing with ViPocket-TTS v2 Thiền Tâm Đức
- **WHEN** `init_engine_with_options` initializes `ViPocketV2` with voice `thien_tam_duc` and synthesis runs
- **THEN** the ONNX session receives `sid = [1]` (`int64[1]`) and `length_scale = 0.85`, returning 24 kHz mono PCM waveform output

#### Scenario: ViPocket-TTS v1 remains unaffected alongside v2
- **WHEN** `init_engine_with_options` initializes `ViPocketV1`
- **THEN** the ONNX session omits the `sid` tensor and runs with the original 3 inputs (`input`, `input_lengths`, `scales`) using `length_scale = 1.0`

#### Scenario: Invalid or unknown ViPocket-TTS v2 voice ID
- **WHEN** `init_engine_with_options` is called for `ViPocketV2` with a voice ID other than `ngoc_huyen` or `thien_tam_duc`
- **THEN** initialization normalizes or rejects the invalid voice safely without panicking or passing an out-of-range speaker ID

### Requirement: Fixed per-voice length scale for ViPocket engines
The application SHALL lock `length_scale` internally for both `ViPocketV1` and `ViPocketV2` rather than exposing it as a user-editable control. `ViPocketV1` SHALL use `length_scale = 1.0`, `ViPocketV2` voice `ngoc_huyen` SHALL use `length_scale = 1.0`, and `ViPocketV2` voice `thien_tam_duc` SHALL use `length_scale = 0.85`. `noise_scale` and `noise_scale_w` SHALL remain adjustable.

#### Scenario: Length scale slider is not shown for ViPocket v1 or v2
- **WHEN** the user opens `VoicesEngineScreen` with either `ViPocketV1` or `ViPocketV2` selected
- **THEN** no `length_scale` slider is rendered, while `noise_scale` and `noise_scale_w` controls remain available

#### Scenario: Switching voices in ViPocket-TTS v2 applies the speaker default length scale
- **WHEN** the user switches `ViPocketV2` from `ngoc_huyen` to `thien_tam_duc`
- **THEN** the effective `length_scale` switches from `1.0` to `0.85` automatically without manual user adjustment

#### Scenario: Persisted user length_scale value is ignored for ViPocket synthesis
- **WHEN** app settings contain a legacy non-default `length_scale` value from an earlier version
- **THEN** synthesis uses the locked engine/voice `length_scale` (`1.0` or `0.85`) instead of the legacy override

### Requirement: Side-by-side ViPocket v1 and v2 selection on mobile and desktop with isolated caching
The application SHALL allow switching between `ViPocketV1` and `ViPocketV2` on both mobile and desktop platforms (keeping `VieNeuV3Turbo` restricted to desktop), and SHALL include engine kind, voice ID, and effective scales in local WAV cache keys so v1 and v2 audio never collide.

#### Scenario: Mobile user switches between ViPocket v1 and v2
- **WHEN** the user opens `VoicesEngineScreen` on Android or iOS
- **THEN** both `ViPocket-TTS v1 (24 kHz)` and `ViPocket-TTS v2 (24 kHz)` chips are selectable, while `VieNeu v3 Turbo` is excluded

#### Scenario: Switching between v1, v2 Ngọc Huyền, and v2 Thiền Tâm Đức isolates WAV cache
- **WHEN** the same utterance is synthesized under `ViPocketV1`, `ViPocketV2/ngoc_huyen`, and `ViPocketV2/thien_tam_duc`
- **THEN** each combination produces a distinct cache key and does not reuse another model or voice's cached audio
