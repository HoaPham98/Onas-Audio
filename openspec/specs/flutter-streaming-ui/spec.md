# flutter-streaming-ui Specification

## Purpose

Provides a responsive, layered Flutter user interface and mock-testable service layer for verifying local assets, initializing the VieNeu-TTS v3 Turbo engine, running Ngọc Huyền PR #234 presets, and inspecting live streaming telemetry.

## Requirements

### Requirement: Layered service abstraction for mockable testing
The Flutter app SHALL access the Rust bridge through an abstract service interface so unit and widget tests can inject a mock implementation without loading native models or audio hardware.

#### Scenario: Widget tests run with mocked speech service
- **WHEN** `flutter test` executes unit or widget tests using generated `mockito` mocks
- **THEN** all UI state transitions, asset checks, preset selection, and metric updates are verified without loading GGUF weights or opening an audio device

### Requirement: Asset validation and engine initialization controls
The UI SHALL display the asset root path, per-file readiness indicators (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `ref_codes.txt`, `speaker.emb.txt`), CPU thread count selector, and an initialize action.

#### Scenario: Speak remains disabled until engine is ready
- **WHEN** assets are missing or the engine has not been initialized
- **THEN** the UI shows per-file status details and keeps the `Speak` button disabled

#### Scenario: Ready state enables synthesis controls
- **WHEN** engine initialization succeeds
- **THEN** the UI displays the ready badge, active audio device info, and enables text input and `Speak`

### Requirement: Responsive synthesis and live telemetry view
The UI SHALL adapt cleanly across desktop and mobile viewport widths, offering editable text input, PR #234 short-sentence and multi-sentence presets, `Speak`/`Stop` controls, and live telemetry cards (`TTFA`, `Frames`, `Duration`, `Elapsed`, `RTF`, `Underruns`, phoneme preview, and run log).

#### Scenario: User triggers PR #234 preset and views live metrics
- **WHEN** the user selects a preset such as `"Hành lý."` or a multi-sentence paragraph and presses `Speak`
- **THEN** the UI disables duplicate `Speak` presses, enables `Stop`, and updates telemetry cards in real time as frames arrive
