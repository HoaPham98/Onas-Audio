## MODIFIED Requirements

### Requirement: Mockable cross-platform file-based audio player backend
The application SHALL expose a mockable `AudioPlayerBackend` contract implemented exclusively in production by `SoLoudPlayerBackend` (`flutter_soloud` with `signalsmith-stretch`) reading local audio files directly without a loopback HTTP proxy and without `just_audio` or `media_kit` dependencies, allowing automated tests to run without native audio plugins.

#### Scenario: Playing local audio files without HTTP loopback proxy
- **WHEN** `SoLoudPlayerBackend` plays an utterance or chapter WAV file on Windows, Linux, macOS, Android, or iOS
- **THEN** it loads the file directly from disk via local file paths without binding a `127.0.0.1` HTTP proxy socket

#### Scenario: Injecting a mock backend in automated tests
- **WHEN** unit or widget tests instantiate playback controllers with a mock `AudioPlayerBackend`
- **THEN** playback, speed, pause, and seek flows execute without initializing native audio plugins

### Requirement: Gapless dynamic playlist playback without Dart sleep timers
The audio player backend SHALL load an initial local WAV file and dynamically append subsequent utterance WAV files and reusable silence WAV files into a continuous gapless playlist without using Dart delay timers between segments.

#### Scenario: Appending prefetched utterances while audio is playing
- **WHEN** the active utterance is playing and subsequent utterance WAVs or silence WAVs are appended to the queue
- **THEN** the player advances seamlessly across queued files without audible gaps or Dart timer pauses

#### Scenario: Appending a segment after the player has reached end-of-queue
- **WHEN** `appendQueueItem` is called after `isCompleted` was emitted at the end of the queue while playback is not paused
- **THEN** `SoLoudPlayerBackend` advances to and plays the newly appended segment instead of remaining stalled at EOF

## REMOVED Requirements

### Requirement: Runtime selectable audio player backend in settings
**Reason**: The application is standardizing exclusively on `flutter_soloud` and removing `just_audio` / `media_kit` dependencies so narration and offline background music share a single native mixer across all platforms.
**Migration**: Remove `AudioPlayerEngine`, `JustAudioPlayerBackend`, `SwitchableAudioPlayerBackend`, the `BACKEND PHÁT ÂM THANH` settings UI, and `audioPlayerEngine` persistence logic; any legacy `audioPlayerEngine` row in Drift `AppSettings` is safely ignored with no schema migration.
