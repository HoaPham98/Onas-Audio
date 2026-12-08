# Spec Delta

## MODIFIED Requirements

### Requirement: Adaptive streaming vs pre-render by weighted avgRTF
The coordinator SHALL record synthesis elapsed and audio durations into the shared telemetry tracker to compute weighted `avgRTF`, and under `Auto` synthesis policy SHALL stream with hybrid lookahead `20s / [2, 6]` (`targetRealSeconds / [minUtterances, maxUtterances]`) when `avgRTF < 0.85` (or unmeasured), deepen lookahead to `40s / [4, 8]` when `0.85 <= avgRTF < 1.30`, and pre-render the chapter archive before starting playback when `avgRTF >= 1.30` unless overridden.

#### Scenario: Deep-buffer and auto pre-render thresholds
- **WHEN** cumulative `avgRTF` rises into `[0.85, 1.30)` or `>= 1.30` under `Auto` policy for an uncached chapter
- **THEN** the coordinator switches hybrid lookahead to `40s / [4, 8]` in `[0.85, 1.30)` and pre-renders the full chapter archive before starting playback when `avgRTF >= 1.30`
