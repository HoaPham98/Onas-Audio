# Spec Delta: flutter-streaming-ui

## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: User-selectable compute backend and device-aware thread configuration
`VoicesEngineScreen` (`_EngineTelemetryCard`) SHALL let users select the TTS compute backend (`CPU` default, or `Vulkan (GPU)` / `Metal (GPU)`) and CPU thread count (`1..logicalCores`), persist both in `AppSettings`, hot-reinitialize the engine while resetting `EngineTelemetryTracker`, and distinguish intentional `CPU` selection from GPU fallback without overflow at `375dp` or `2.0x` text scale.

#### Scenario: Switching compute backend or thread count hot-reinitializes and resets telemetry
- **WHEN** the user changes the compute backend between `CPU` and platform GPU (`Vulkan (GPU)` or `Metal (GPU)`) or adjusts the CPU thread count
- **THEN** the selection persists across restarts, cumulative telemetry counters reset to zero, and the active session re-initializes serially through the synthesis scheduler with the new settings

#### Scenario: Distinguishing explicit CPU selection from GPU fallback
- **WHEN** the active backend is `cpu`
- **THEN** `VoicesEngineScreen` displays `CPU` without a GPU error warning when `CPU` was explicitly selected, and displays `CPU (Fallback)` with the fallback reason when `GPU` initialization failed
