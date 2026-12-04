# windows-native-smtc Specification

## Purpose
TBD - created by archiving change native-windows-smtc-bridge. Update Purpose after archive.

## Requirements

### Requirement: Window-bound Windows SMTC session registration
The Windows desktop application SHALL bind `SystemMediaTransportControls` to its top-level application window on the UI thread so Windows 10 and Windows 11 media hubs recognize the active audiobook session regardless of the active audio playback backend.

#### Scenario: Registering SMTC session on Windows startup and playback
- **WHEN** the Windows desktop application launches and starts playing an audiobook chapter on either `SoLoud` or `just_audio`
- **THEN** the Windows SMTC session becomes active in the OS media hub (`GlobalSystemMediaTransportControlsSessionManager` / Quick Settings `Win + A`) with `MediaPlaybackType::Music` metadata and current playback status

#### Scenario: Updating chapter metadata and local cover artwork
- **WHEN** an audiobook chapter with a local cover image is loaded on Windows
- **THEN** the SMTC display updater publishes the chapter title, book title, author, and local cover thumbnail without crashing or dropping metadata on Windows file paths

### Requirement: Bidirectional Windows SMTC transport and timeline sync
The Windows desktop application SHALL synchronize playback status, enabled transport buttons, and throttled timeline positions to SMTC, and SHALL route OS transport commands (`play`, `pause`, `stop`, `next`, `previous`, `fastForward`, `rewind`, and timeline `seek`) via agile WinRT event delegates back to the audiobook player controller regardless of whether `SoLoud` or `just_audio` is active.

#### Scenario: Controlling audiobook playback from Windows Quick Settings or media keys
- **WHEN** the user presses Play, Pause, Next, Previous, or scrubs the timeline in Windows Quick Settings or via hardware media keys while `com.onas.onas_app` is the targeted/current SMTC session
- **THEN** the player controller toggles playback, navigates chapters, or seeks to the requested chapter position and updates SMTC state (`Playing` / `Paused`) accordingly

#### Scenario: Cleanly releasing SMTC on window close
- **WHEN** the Windows desktop application window closes or the bridge is disposed
- **THEN** SMTC event handlers are unregistered and the transport session transitions cleanly without dangling callbacks

### Requirement: Debug and Release Windows build compatibility without Rust SMTC plugin
The Windows build SHALL compile and link the native SMTC bridge within the runner target using standard Windows SDK COM/WRL headers so `flutter build windows --debug`, `flutter build windows --release`, and `flutter test` succeed cleanly on MSVC 14.51+ without external `cargokit` Rust SMTC plugins.

#### Scenario: Building Windows Debug and Release targets cleanly
- **WHEN** `flutter build windows --debug`, `flutter build windows --release`, and `flutter test` are executed on Windows
- **THEN** all builds and unit tests pass without `cargokit` symlink errors or `<experimental/coroutine>` compiler errors

### Requirement: Automated Windows WinRT SMTC round-trip verification
The repository SHALL include a Windows verification script using WinRT `GlobalSystemMediaTransportControlsSessionManager` to inspect the active `com.onas.onas_app` session and verify OS-level `TryPlayAsync`, `TryPauseAsync`, and timeline/transport state transitions against the running desktop binary.

#### Scenario: Verifying SMTC round-trip state transitions from Windows OS
- **WHEN** `scripts/test_windows_smtc.ps1` runs against a running `onas_app.exe` session with an active audiobook chapter
- **THEN** the script verifies `com.onas.onas_app` metadata and transport controls, invokes OS SMTC commands (`TryPlayAsync` / `TryPauseAsync`), and asserts that `PlaybackStatus` transitions accordingly within the timeout
