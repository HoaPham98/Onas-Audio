## ADDED Requirements

### Requirement: Embedded VPRT v1 router-guided ViPocket phonemization
For both `ViPocketV1` and `ViPocketV2` synthesis, the backend SHALL load the embedded VPRT v1 micro-router once and route raw text through router-guided phonemization (`frontend v3.0.0`) rather than the rule-based fallback.

#### Scenario: Router-guided phonemization is active for ViPocket synthesis
- **WHEN** `ViPocketV1` or `ViPocketV2` synthesizes bilingual Vietnamese/English text containing ambiguous abbreviations, acronyms, or numeric units
- **THEN** the backend invokes router-guided phonemization using the embedded VPRT v1 micro-router without requiring any extra downloaded router file

#### Scenario: Embedded micro-router is reused across engine re-initializations
- **WHEN** the user switches between `ViPocketV1` and `ViPocketV2` or re-initializes the engine with a new thread count
- **THEN** the backend reuses the already-initialized embedded micro-router instead of re-parsing the router binary on each init

### Requirement: In-place speaker switching for ViPocket-TTS v2
When `ViPocketV2` is already loaded with the same model asset root and thread count, changing between `ngoc_huyen` and `thien_tam_duc` SHALL update the active speaker ID, locked length scale, and reported active voice in place without reloading the ONNX session from disk.

#### Scenario: Switching from Ngọc Huyền to Thiền Tâm Đức reuses the loaded session
- **WHEN** `init_engine_with_options` is called for `ViPocketV2` with `thien_tam_duc` while `ViPocketV2` is already loaded for the same asset root and thread count with `ngoc_huyen`
- **THEN** the backend updates the active speaker to `sid = 1` with `length_scale = 0.85`, reports `active_voice = "thien_tam_duc"`, and skips reloading the ONNX graph and dictionary

#### Scenario: Changing engine, asset root, or thread count reloads the session
- **WHEN** `init_engine_with_options` is called with a different engine kind, asset root, or thread count
- **THEN** the backend drops the previous session and loads a new session for the requested configuration

### Requirement: Versioned ViPocket cache key namespace
Local WAV cache keys for `ViPocketV1` and `ViPocketV2` SHALL include the frontend revision tag (`f3`) so audio produced by `frontend v3.0.0` does not collide with or reuse pre-router or poisoned earlier cache entries.

#### Scenario: ViPocket v1 and v2 cache keys include frontend revision tag
- **WHEN** `effectiveLocalCacheVoiceId` is computed for `ViPocketV1`, `ViPocketV2/ngoc_huyen`, and `ViPocketV2/thien_tam_duc`
- **THEN** the resulting cache keys contain `:f3:` (for example `vipocket_v1:f3:n0.667_l1.000_w0.450`, `vipocket_v2:ngoc_huyen:f3:n0.667_l1.000_w0.450`, and `vipocket_v2:thien_tam_duc:f3:n0.667_l0.850_w0.450`)

#### Scenario: Pre-existing unversioned ViPocket cache entries are ignored
- **WHEN** a chapter already has cached WAV entries stored under the legacy unversioned `vipocket_v2:thien_tam_duc:n0.667_l0.850_w0.450` key
- **THEN** playback treats those entries as a cache miss and synthesizes fresh audio under the `f3` key
