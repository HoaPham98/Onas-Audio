# poc-desktop-ui Specification

## Purpose

Provides a focused Windows desktop PoC interface in Tauri 2 for configuring and verifying local model/voice/G2P assets, testing Ngọc Huyền PR #234 short-sentence and long-form streaming synthesis, and inspecting live latency metrics.

## Requirements

### Requirement: Local asset configuration and readiness status
The UI SHALL allow the user to specify or inspect the local asset root directory, validate presence of required files (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, and `voices/ngoc_huyen/speaker.emb.txt`), and trigger engine initialization with configurable CPU thread count.

#### Scenario: Missing assets reported clearly before initialization
- **WHEN** the user opens the PoC or selects an asset directory missing one or more required files
- **THEN** the UI displays per-file readiness indicators showing which asset is missing and keeps the Speak control disabled until the engine is initialized

#### Scenario: Successful initialization enables synthesis controls
- **WHEN** all required assets pass validation and the user initializes the engine
- **THEN** the UI transitions to Ready state, reports the active model/voice/thread configuration, and enables the text input and Speak controls

### Requirement: Free-text synthesis and PR #234 regression presets
The UI SHALL provide an editable text input, Speak and Stop controls, and one-click presets covering both short-sentence repetition regression cases from VieNeu-TTS issue #219 / PR #234 and multi-sentence Vietnamese/English streaming paragraphs.

#### Scenario: User triggers a PR #234 short-sentence preset
- **WHEN** the user selects a short preset such as `"Hành lý."` and clicks Speak
- **THEN** the UI populates the input (if preset-selected), disables duplicate Speak triggers while active, enables Stop, and streams audio for that sentence

#### Scenario: User stops active playback
- **WHEN** the user clicks Stop during streaming playback
- **THEN** the UI sends the stop command, updates status to Stopping/Idle, and restores Speak once ready

### Requirement: Live streaming telemetry readout
The UI SHALL display real-time synthesis and audio playback metrics updated via backend events for the active and most recent utterance.

#### Scenario: Metrics update live from first frame to completion
- **WHEN** a synthesis run streams frames and completes
- **THEN** the UI displays TTFA (ms), emitted 80 ms frame count, generated audio duration (s), total elapsed time (s), RTF, ring-buffer underrun count, and any runtime or validation error message
