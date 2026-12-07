# Spec Delta: chapter-playback-coordinator

## ADDED Requirements

### Requirement: Adaptive streaming vs pre-render by weighted avgRTF
The coordinator SHALL record synthesis elapsed and audio durations into the shared telemetry tracker to compute weighted `avgRTF`, and under `Auto` synthesis policy SHALL stream with `N = 2` lookahead when `avgRTF < 0.85` (or unmeasured), deepen lookahead to `N = 4` when `0.85 <= avgRTF < 1.30`, and pre-render the chapter archive before starting playback when `avgRTF >= 1.30` unless the user overrides the policy.

#### Scenario: Deep-buffer and auto pre-render thresholds
- **WHEN** cumulative `avgRTF` rises into `[0.85, 1.30)` or `>= 1.30` under `Auto` policy for an uncached chapter
- **THEN** the coordinator switches lookahead to `4` utterances in `[0.85, 1.30)` and pre-renders the full chapter archive before starting playback when `avgRTF >= 1.30`

### Requirement: Pauseable multi-chapter pre-render queue
The system SHALL support queueing one or more chapters (e.g., next `N` chapters or an entire book) to render into pinned `chapter.wav` archives with per-chapter progress reporting, pause/resume/cancel controls, and persistence of completed chapters across app restarts.

#### Scenario: Queueing and pausing multi-chapter pre-render
- **WHEN** the user queues multiple chapters for offline pre-rendering and pauses or cancels mid-queue
- **THEN** already-completed chapters remain saved and pinned as `chapter.wav` archives while pending chapters can be resumed later without re-rendering finished chapters
