# Spec Delta: library-and-reader-ui

## MODIFIED Requirements

### Requirement: Persistent Mini-Player and Full Player controls
The shell SHALL display a persistent Mini-Player when a book is loaded, allowing expansion to a Full Player with Play/Pause, `-15s`/`+15s` seek, playback speed (`0.8x`–`2.0x`), offline chapter pin, and sleep timer controls without exposing a placeholder voice selector.

#### Scenario: Expanding Mini-Player to Full Player
- **WHEN** the user activates the persistent Mini-Player
- **THEN** the Full Player opens showing book cover, current chapter/sentence context, scrub bar, speed/sleep-timer/offline-pin controls, and tabular time readout
