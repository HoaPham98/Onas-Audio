## ADDED Requirements

### Requirement: Single-row compact audio footer on mobile viewports
On Compact viewports (`< 600dp`), `EreaderCompactAudioFooter` SHALL arrange the playback speed trigger, sleep timer trigger, and tabular elapsed/remaining timers on a single horizontal row (`>= 48dp` touch targets and `>= 8dp` spacing) without wrapping pills onto a second vertical row.

#### Scenario: Speed, sleep timer, and timers stay on one row at 375dp width
- **WHEN** `EreaderCompactAudioFooter` renders on a `375x812` viewport with active playback
- **THEN** the speed control (`1×`), sleep timer control, and `elapsed / -remaining` timer readout fit on a single horizontal row with no vertical wrapping, no horizontal overflow, and `>= 48x48dp` hit targets
