# os-media-controls-and-background-audio Specification

## Purpose
Exposes cross-platform operating-system media center controls, lock-screen metadata, cover artwork, audio-interruption handling, and background playback execution for audiobook playback across Android, iOS, macOS, Windows, and Linux regardless of the active audio engine.

## Requirements

### Requirement: Cross-platform audiobook media center metadata and controls
The system SHALL publish the active audiobook's chapter metadata, cover artwork URI, playback speed, chapter duration, and audiobook transport actions (`-15s` rewind, Play/Pause, `+15s` fast-forward, previous chapter, next chapter, timeline seek, and speed adjustment) to native OS media hubs (Android Notification/Lock Screen, iOS/macOS Now Playing & Control Center, Windows SMTC, and Linux MPRIS) identically regardless of which playback backend is active.

#### Scenario: Updating OS media metadata when starting or changing a chapter
- **WHEN** audiobook playback loads a book or transitions to a chapter
- **THEN** the OS media session receives updated metadata with `title` set to the chapter title, `album` set to the book title, `artist` set to the author, `duration` set to the chapter duration, and `artUri` pointing to a readable cover URI when a cover image exists

#### Scenario: Handling OS media commands from lock screen or hardware keys
- **WHEN** the user triggers `play`, `pause`, `rewind`, `fastForward`, `skipToPrevious`, `skipToNext`, `seek`, `setSpeed`, or `stop` from OS media notifications, lock screen controls, Bluetooth headset buttons, or desktop media keys
- **THEN** playback state updates accordingly in the active audiobook controller, including `±15s` jumps on `rewind`/`fastForward`, chapter navigation on `skipToPrevious`/`skipToNext`, and accurate intra-chapter seeking across both merged chapter archives and utterance playlists

#### Scenario: Throttling OS playback-state broadcasts
- **WHEN** intra-chapter playback position advances steadily during normal playback
- **THEN** the media session updates OS state on playback state transitions, seeks, speed changes, chapter changes, or timeline drift exceeding `1.5s`, rather than flooding OS channels on every 80 ms UI tick

### Requirement: Unified audio focus, interruption, and noisy-disconnect handling
The system SHALL manage audio interruptions (phone calls, alarms, ducking notifications) and noisy route changes (headphone unplug or Bluetooth disconnect) through a single unified policy across all playback backends.

#### Scenario: Disconnecting headphones or Bluetooth audio output
- **WHEN** the operating system signals a noisy audio route disconnect while playback is active
- **THEN** playback pauses immediately without automatically resuming when an audio output device reconnects

#### Scenario: Pausing for transient interruptions and speech-friendly ducking
- **WHEN** an OS audio interruption begins with type `pause` or `duck` while playback is active
- **THEN** speech playback pauses immediately, and if playback was active at interruption start and the interruption ends with `shouldResume` while the user has not manually paused or stopped in the interim, playback resumes automatically

#### Scenario: Avoiding duplicate interruption handling across backends
- **WHEN** multiple playback backends are supported in the application
- **THEN** backend-internal interruption listeners are disabled where redundant so interruption state transitions execute once per OS event identically on every backend

### Requirement: Background playback and platform media permissions
The system SHALL declare platform background audio capabilities, request runtime notification permission (`POST_NOTIFICATIONS`) on Android 13+, configure a monochrome small notification icon and foreground media service settings so OEM Android ROMs (including Android 16 OriginOS and LineageOS) display media controls reliably, and expose readable local cover-art URIs so playback continues uninterrupted when the screen turns off or the application enters the background and tears down cleanly when stopped.

#### Scenario: Continuing playback in the background on mobile platforms
- **WHEN** audiobook playback is active and the application moves to the background or the screen locks on Android or iOS
- **THEN** Android runs a `mediaPlayback` foreground service notification with a monochrome small icon after requesting `POST_NOTIFICATIONS` on Android 13+, iOS maintains background audio execution via declared audio background mode, and chapter playback advances across queued utterances without premature OS suspension

#### Scenario: Exposing local EPUB cover art safely across OS sandboxes
- **WHEN** an imported EPUB has a locally extracted cover image stored inside private application storage
- **THEN** Android exposes the cover image via a `content://` `FileProvider` URI rather than a raw `file://` path, while desktop and Apple platforms resolve a readable `file://` URI, falling back safely to omitted artwork if the file is absent

#### Scenario: Releasing foreground media session on explicit stop
- **WHEN** the user triggers Stop or playback completes at the end of a book or sleep timer
- **THEN** the active media session clears playing state and releases background foreground-service priority cleanly

### Requirement: Testable media-session coordination without native OS channels
The system SHALL decouple media-session synchronization and audio-session reaction logic behind injectable Flutter contracts so automated tests verify control routing, state throttling, artwork URI resolution, and interruption transitions without initializing native platform channels.

#### Scenario: Running automated media-session unit tests without native audio plugins
- **WHEN** `flutter test` executes unit tests covering media controls, chapter timeline seeking, and interruption handling
- **THEN** all command routing, state emission, and pause/resume transitions pass deterministically with fake controllers and streams
