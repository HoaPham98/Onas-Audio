# Spec Delta

## ADDED Requirements

### Requirement: Router telemetry capture toggle and status in Engine & Cài đặt
`VoicesEngineScreen` SHALL provide, inside its developer-tools section, a router telemetry capture toggle and a live status readout showing whether capture is active, the number and total size of persisted segment files, the storage directory, and any storage error, persisted through app settings and rendered without overflow at `375dp` width or `2.0x` text scale.

#### Scenario: Toggling router telemetry capture
- **WHEN** the user turns the router telemetry capture switch on or off in the developer-tools section
- **THEN** the screen updates the switch and status immediately, persists the enabled state, and Rust emission and local persistence start or stop accordingly

#### Scenario: Status reflects persisted telemetry segments
- **WHEN** the screen is opened while capture is enabled and has written one or more segments
- **THEN** the card shows the active status, the segment count, the total persisted bytes, and the storage directory path

#### Scenario: Storage error is visible
- **WHEN** the local telemetry sink reports a write error while capture is enabled
- **THEN** the card displays an error status without hiding the toggle or the storage path

#### Scenario: Toggle and status remain accessible on small or large text layouts
- **WHEN** the screen is displayed at `375dp` width with `2.0x` text scaling
- **THEN** the capture toggle, status text, and path render without overflow and the switch remains reachable and labelled for assistive technologies
