# Spec Delta: windows-native-smtc

## MODIFIED Requirements

### Requirement: Bidirectional Windows SMTC transport and timeline sync
The Windows desktop application SHALL synchronize playback status, enabled transport buttons, and throttled timeline positions to SMTC, and SHALL route OS transport commands (`play`, `pause`, `stop`, `next`, `previous`, `fastForward`, `rewind`, and timeline `seek`) via agile WinRT event delegates back to the audiobook player controller regardless of whether `SoLoud` or `just_audio` is active.

#### Scenario: Controlling audiobook playback from Windows Quick Settings or media keys
- **WHEN** the user presses Play, Pause, Next, Previous, or scrubs the timeline in Windows Quick Settings or via hardware media keys while `com.onas.onas_app` is the targeted/current SMTC session
- **THEN** the player controller toggles playback, navigates chapters, or seeks to the requested chapter position and updates SMTC state (`Playing` / `Paused`) accordingly

#### Scenario: Cleanly releasing SMTC on window close
- **WHEN** the Windows desktop application window closes or the bridge is disposed
- **THEN** SMTC event handlers are unregistered and the transport session transitions cleanly without dangling callbacks

## ADDED Requirements

### Requirement: Automated Windows WinRT SMTC round-trip verification
The repository SHALL include a Windows verification script using WinRT `GlobalSystemMediaTransportControlsSessionManager` to inspect the active `com.onas.onas_app` session and verify OS-level `TryPlayAsync`, `TryPauseAsync`, and timeline/transport state transitions against the running desktop binary.

#### Scenario: Verifying SMTC round-trip state transitions from Windows OS
- **WHEN** `scripts/test_windows_smtc.ps1` runs against a running `onas_app.exe` session with an active audiobook chapter
- **THEN** the script verifies `com.onas.onas_app` metadata and transport controls, invokes OS SMTC commands (`TryPlayAsync` / `TryPauseAsync`), and asserts that `PlaybackStatus` transitions accordingly within the timeout
