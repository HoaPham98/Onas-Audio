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
The UI SHALL display the asset root path, per-file readiness indicators (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `ref_codes.txt`, `speaker.emb.txt`), a device-spec-aware CPU thread count selector spanning `1..logicalCores` (defaulting to the recommended thread count), and an initialize action.

#### Scenario: Speak remains disabled until engine is ready
- **WHEN** assets are missing or the engine has not been initialized
- **THEN** the UI shows per-file status details and keeps the `Speak` button disabled

#### Scenario: Ready state enables synthesis controls
- **WHEN** engine initialization succeeds
- **THEN** the UI displays the ready badge, active audio device info, and enables text input and `Speak`

#### Scenario: Thread options reflect device logical core count
- **WHEN** the app opens on devices with differing CPU core counts (for example 4, 8, or 16 logical cores)
- **THEN** the thread selector exposes `1..logicalCores` instead of a fixed `[1, 2, 4, 6, 8]` list and defaults to `clamp(logicalCores ~/ 2, 2, 8)`

### Requirement: Responsive synthesis and live telemetry view
The UI SHALL adapt cleanly across desktop and mobile viewport widths, offering editable text input, PR #234 short-sentence and multi-sentence presets, `Speak`/`Stop` controls, and live telemetry cards (`TTFA`, `Frames`, `Duration`, `Elapsed`, `RTF`, `Underruns`, phoneme preview, and run log).

#### Scenario: User triggers PR #234 preset and views live metrics
- **WHEN** the user selects a preset such as `"Hành lý."` or a multi-sentence paragraph and presses `Speak`
- **THEN** the UI disables duplicate `Speak` presses, enables `Stop`, and updates telemetry cards in real time as frames arrive

### Requirement: Active compute backend, weighted average RTF, and synthesis policy UI
`VoicesEngineScreen` (`Engine & Cài đặt`) SHALL display `_EngineTelemetryCard` with the active compute backend (`Vulkan (GPU)`, `Metal (GPU)`, or `CPU (Fallback)`), tabular weighted `avgRTF` with status label, latest `TTFA`, measured utterance count, a reset action, and a persisted 3-option synthesis policy selector (`Tự động`, `Stream`, `Tạo trước`) per `knowledge/design/ui-responsive-system.md` Section 5.

#### Scenario: Viewing active backend and cumulative weighted avgRTF
- **WHEN** the engine initializes and synthesizes one or more utterances in either live test or audiobook playback
- **THEN** `VoicesEngineScreen` displays the resolved `activeBackend` (`Vulkan (GPU)`, `Metal (GPU)`, or `CPU (Fallback)`), weighted `avgRTF` (`totalSynthMs / totalAudioMs`) with status label, latest `TTFA`, and measured utterance count without overflow on `375dp` or `2.0x` text scale

#### Scenario: Overriding adaptive synthesis policy
- **WHEN** the user switches the synthesis policy between `Tự động`, `Stream`, and `Tạo trước`
- **THEN** the selection persists across app restarts and immediately governs how subsequent uncached chapters start playback

### Requirement: Pre-render progress feedback and TOC offline preparation controls
`ReaderScreen` and `FullPlayerView` SHALL surface non-blocking feedback when `avgRTF >= 1.30` triggers Auto Pre-render, display per-sentence pre-render progress (`"Đang tạo âm thanh: X/Y câu (Z%)..."`) on `FullPlayerView`, and provide a `"Chuẩn bị nghe offline"` action at the top of the Chapter TOC (`3` / `10` / all remaining chapters) with `offline_pin` indicators on completed chapters and `_PreRenderQueueCard` (`Tạm dừng` / `Tiếp tục`, `Hủy`).

#### Scenario: Queueing offline chapters from Reader TOC and viewing progress
- **WHEN** the user taps `"Chuẩn bị nghe offline"` in the Chapter TOC and picks a chapter scope
- **THEN** `_PreRenderQueueCard` displays live chapter/sentence progress with `Tạm dừng`/`Hủy` controls and completed chapters gain an offline-ready pin icon in the TOC

### Requirement: User-selectable compute backend and device-aware thread configuration
`VoicesEngineScreen` (`_EngineTelemetryCard`) SHALL let users select the TTS compute backend (`CPU` default, or `Vulkan (GPU)` / `Metal (GPU)`) and CPU thread count (`1..logicalCores`), persist both in `AppSettings`, hot-reinitialize the engine while resetting `EngineTelemetryTracker`, and distinguish intentional `CPU` selection from GPU fallback without overflow at `375dp` or `2.0x` text scale.

#### Scenario: Switching compute backend or thread count hot-reinitializes and resets telemetry
- **WHEN** the user changes the compute backend between `CPU` and platform GPU (`Vulkan (GPU)` or `Metal (GPU)`) or adjusts the CPU thread count
- **THEN** the selection persists across restarts, cumulative telemetry counters reset to zero, and the active session re-initializes serially through the synthesis scheduler with the new settings

#### Scenario: Distinguishing explicit CPU selection from GPU fallback
- **WHEN** the active backend is `cpu`
- **THEN** `VoicesEngineScreen` displays `CPU` without a GPU error warning when `CPU` was explicitly selected, and displays `CPU (Fallback)` with the fallback reason when `GPU` initialization failed
