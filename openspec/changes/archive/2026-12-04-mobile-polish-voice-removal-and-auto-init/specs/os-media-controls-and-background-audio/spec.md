# Spec Delta: os-media-controls-and-background-audio

## MODIFIED Requirements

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
