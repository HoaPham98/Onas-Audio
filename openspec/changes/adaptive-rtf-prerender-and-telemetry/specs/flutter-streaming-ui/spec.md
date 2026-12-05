# Spec Delta: flutter-streaming-ui

## ADDED Requirements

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
