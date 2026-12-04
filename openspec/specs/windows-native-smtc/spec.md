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
The Windows desktop application SHALL synchronize playback status, enabled transport buttons, and throttled timeline positions to SMTC, and SHALL route OS transport commands (`play`, `pause`, `stop`, `next`, `previous`, `fastForward`, `rewind`, and timeline `seek`) back to the audiobook player controller.

#### Scenario: Controlling audiobook playback from Windows Quick Settings or media keys
- **WHEN** the user presses Play, Pause, Next, Previous, or scrubs the timeline in Windows Quick Settings or via hardware media keys
- **THEN** the player controller toggles playback, navigates chapters, or seeks to the requested chapter position and updates SMTC state accordingly

#### Scenario: Cleanly releasing SMTC on window close
- **WHEN** the Windows desktop application window closes or the bridge is disposed
- **THEN** SMTC event handlers are unregistered and the transport session transitions cleanly without dangling callbacks

### Requirement: Debug and Release Windows build compatibility without Rust SMTC plugin
The Windows build SHALL compile and link the native SMTC bridge within the runner target using standard Windows SDK COM/WRL headers so `flutter build windows --debug`, `flutter build windows --release`, and `flutter test` succeed cleanly on MSVC 14.51+ without external `cargokit` Rust SMTC plugins.

#### Scenario: Building Windows Debug and Release targets cleanly
- **WHEN** `flutter build windows --debug`, `flutter build windows --release`, and `flutter test` are executed on Windows
- **THEN** all builds and unit tests pass without `cargokit` symlink errors or `<experimental/coroutine>` compiler errors
