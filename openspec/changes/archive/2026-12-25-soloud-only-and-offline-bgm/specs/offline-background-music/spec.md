# offline-background-music Specification

## Purpose
Provides offline, user-imported background music (BGM) supporting `.ogg` and `.mp3` audio files stored locally in private app storage and mixed simultaneously alongside audiobook narration with independent volume control, smooth fade transitions, global persisted preferences, and narration-lifecycle synchronization.

## ADDED Requirements

### Requirement: User-imported offline BGM playback supporting OGG and MP3
The application SHALL allow users to import local `.ogg` and `.mp3` audio files from their device into private application storage, delete imported tracks, and play the selected track offline as a seamless looping background layer mixed simultaneously with audiobook narration without committing copyrighted audio to the repository and without altering narration playback speed or pitch.

#### Scenario: Importing and playing an OGG or MP3 background track alongside narration
- **WHEN** the user imports a local `.ogg` or `.mp3` file via the file picker, selects it, and audiobook narration is playing
- **THEN** the file is copied into private application storage, persists across app restarts, and plays continuously in a loop mixed beneath the narration voice while offline

#### Scenario: Rejecting unsupported file extensions or cancelled picks safely
- **WHEN** the user cancels the file picker or selects a file whose extension is neither `.ogg` nor `.mp3`
- **THEN** no entry is added to the BGM library, existing playback continues unaffected, and unsupported selections surface an informative message

#### Scenario: Deleting an imported background music track
- **WHEN** the user deletes an imported BGM track (including the currently active track)
- **THEN** the stored audio file and metadata entry are removed, and if that track was active it stops cleanly and disables BGM

#### Scenario: Narration speed changes do not affect background music
- **WHEN** the user changes audiobook narration speed between `0.8x` and `2.0x` while background music is active
- **THEN** narration speed and pitch-preservation update normally while background music continues playing at its natural `1.0x` tempo and pitch

#### Scenario: Handling empty library or missing/unreadable BGM file gracefully
- **WHEN** no BGM tracks have been imported or an imported file is missing or unreadable on disk
- **THEN** audiobook narration continues playing without interruption and the background music UI surfaces an informative state without crashing

### Requirement: Independent volume control and smooth fade transitions
The application SHALL provide an independent background music volume control spanning `0%` to `100%` (defaulting to `20%`) and SHALL apply smooth fade-in and fade-out transitions when background music starts, pauses, stops, or switches tracks.

#### Scenario: Adjusting background music volume during playback
- **WHEN** the user drags the background music volume slider between `0%` and `100%` while narration and BGM are active
- **THEN** BGM loudness updates immediately without modifying narration loudness

#### Scenario: Rapid pause and resume cancels stale fade-out transitions
- **WHEN** narration pauses (triggering a BGM fade-out) and resumes before the fade-out finishes
- **THEN** the pending fade-out pause is cancelled and BGM fades smoothly back to the configured target volume instead of stalling in silence

#### Scenario: Switching tracks cleanly releases the previous track
- **WHEN** the user selects a different BGM track while one is active
- **THEN** the previous track stops and releases its audio resources before the new track loops and fades in

### Requirement: Synchronization with narration lifecycle and OS audio interruptions
The application SHALL synchronize background music playback with audiobook narration playback state, sleep timer completion, explicit stop, and OS audio interruption / noisy-disconnect policies.

#### Scenario: Pausing and resuming BGM with narration
- **WHEN** the user pauses or resumes audiobook narration while BGM is enabled
- **THEN** BGM fades out and pauses when narration pauses, and resumes with a fade-in when narration resumes

#### Scenario: Stopping BGM on sleep timer expiry or OS interruptions
- **WHEN** the sleep timer expires, playback stops, headphones/Bluetooth disconnect, or an OS interruption pauses narration
- **THEN** BGM fades out and pauses/stops together with narration, and resumes automatically only if narration itself resumes after a transient interruption

### Requirement: Global persisted background music preferences
The application SHALL persist the imported BGM library metadata (track id, display title, local filename), enabled state, selected track identifier, and volume level globally across the app and restore them on launch without requiring a database schema migration.

#### Scenario: Restoring imported BGM library and settings after app restart
- **WHEN** the user imports a BGM track, enables it, sets volume to `35%`, closes the app, and relaunches it
- **THEN** the imported track list, enabled state, selected track identifier, and `35%` volume are restored from persisted app settings
