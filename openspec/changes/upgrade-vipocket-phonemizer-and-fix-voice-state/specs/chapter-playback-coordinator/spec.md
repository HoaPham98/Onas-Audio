## ADDED Requirements

### Requirement: Engine and voice matched readiness verification
Before reporting ready or running synthesis, playback, or preview, the synthesis scheduler SHALL verify that the loaded native engine matches the currently requested engine kind and voice ID (plus asset root and thread count when provided), and SHALL re-initialize the native engine whenever any of them differs.

#### Scenario: Switching target engine or voice while native session holds another engine
- **WHEN** `ensureEngineReady` is invoked after the UI switched to `ViPocketV2` / `thien_tam_duc` while the native engine is still ready on `ViPocketV1` or `ViPocketV2` / `ngoc_huyen`
- **THEN** the scheduler does not short-circuit on readiness and instead initializes `ViPocketV2` with `thien_tam_duc` before returning ready

#### Scenario: Mismatched readiness fails cleanly when target assets are missing
- **WHEN** the UI switched to `ViPocketV2` before its model file is downloaded and playback or readiness is requested
- **THEN** the scheduler invalidates prior readiness, checks the target engine's assets, and returns not ready rather than synthesizing with the previously loaded engine

#### Scenario: Matching loaded engine and voice reuses warm session
- **WHEN** `ensureEngineReady` is invoked and the native engine is already ready with the exact requested engine kind and voice ID
- **THEN** the scheduler returns ready immediately without triggering re-initialization

### Requirement: Re-initialization after asset download and during active synthesis
The TTS controller SHALL automatically initialize the active engine once `downloadAssets` completes with valid assets, SHALL re-initialize on engine or voice changes whenever target assets are ready regardless of whether the prior phase was `ready`, `synthesizing`, or `stopping`, and SHALL ensure engine/voice readiness before running voice preview.

#### Scenario: Downloading ViPocket-TTS v2 initializes the newly downloaded engine
- **WHEN** the user selects `ViPocketV2` (including `thien_tam_duc`) before its model exists and completes `downloadAssets`
- **THEN** the controller initializes `ViPocketV2` with the selected voice automatically once verification succeeds

#### Scenario: Changing voice while chapter synthesis is active still re-initializes
- **WHEN** the user switches `ViPocketV2` from `ngoc_huyen` to `thien_tam_duc` while the engine phase is `synthesizing` or `stopping`
- **THEN** the controller stops active playback/preview and queues re-initialization for `thien_tam_duc` instead of skipping re-init because the phase was not `ready`

#### Scenario: Voice preview verifies active engine and voice before synthesizing
- **WHEN** the user taps preview after switching engine or voice
- **THEN** `speak` ensures the native session matches the selected engine and voice before calling synthesis, preventing preview audio from playing the wrong voice
