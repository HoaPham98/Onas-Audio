# flutter-file-based-audio-player Specification

## Purpose
Provides a cross-platform, background-safe Flutter audio playback engine with runtime-selectable backends (`JustAudioPlayerBackend` and `SoLoudPlayerBackend`) that play local WAV files and chapter archives directly without a local HTTP stream proxy, supporting gapless playlists, true pause/resume, pitch-preserving speed scaling, real-time position tracking, and millisecond seeking.

## Requirements

### Requirement: Mockable cross-platform file-based audio player backend
The application SHALL expose a mockable `AudioPlayerBackend` contract implemented by `JustAudioPlayerBackend` and `SoLoudPlayerBackend` (`flutter_soloud` with `signalsmith-stretch`) reading local audio files directly without a loopback HTTP proxy, allowing tests to run without native audio plugins.

#### Scenario: Playing local audio files without HTTP loopback proxy
- **WHEN** `JustAudioPlayerBackend` or `SoLoudPlayerBackend` plays an utterance or chapter WAV file on Windows, Linux, macOS, Android, or iOS
- **THEN** it loads the file directly from disk via local file paths without binding a `127.0.0.1` HTTP proxy socket

#### Scenario: Injecting a mock backend in automated tests
- **WHEN** unit or widget tests instantiate playback controllers with a mock `AudioPlayerBackend`
- **THEN** playback, speed, pause, and seek flows execute without initializing native audio plugins

### Requirement: Runtime selectable audio player backend in settings
The application SHALL allow users to switch between `just_audio` and `SoLoud (signalsmith-stretch)` in `VoicesEngineScreen` when using the local offline TTS provider, persisting the `AudioPlayerEngine` choice in `AppSettings`, cleanly stopping the outgoing backend, lazy-initializing only the selected backend, and automatically routing playback through `SoLoudPlayerBackend` whenever `TtsProviderMode.remoteOpenAi` is active.

#### Scenario: Switching audio backend in settings
- **WHEN** the user selects a different `AudioPlayerEngine` in `VoicesEngineScreen`
- **THEN** the selection is saved to `AppSettings`, any active playback on the outgoing backend stops cleanly, only the newly selected backend initializes on next use, and subsequent local playback uses it

#### Scenario: Restoring selected audio backend on launch
- **WHEN** the application restarts after an `AudioPlayerEngine` preference was saved
- **THEN** the saved backend preference is restored from `AppSettings` and bound to playback controllers

#### Scenario: Routing remote PCM streaming through SoLoud automatically
- **WHEN** `TtsProviderMode.remoteOpenAi` is active even if `AudioPlayerEngine.justAudio` was previously saved for local playback
- **THEN** playback routes through `SoLoudPlayerBackend` to support live `BufferStream` PCM playback without mutating the user's saved offline `AudioPlayerEngine` preference

### Requirement: Gapless dynamic playlist playback without Dart sleep timers
The audio player backend SHALL load an initial local WAV file and dynamically append subsequent utterance WAV files and reusable silence WAV files into a continuous gapless playlist without using Dart delay timers between segments.

#### Scenario: Appending prefetched utterances while audio is playing
- **WHEN** the active utterance is playing and subsequent utterance WAVs or silence WAVs are appended to the queue
- **THEN** the player advances seamlessly across queued files without audible gaps or Dart timer pauses

#### Scenario: Appending a segment after the player has reached end-of-queue
- **WHEN** `appendQueueItem` is called after `isCompleted` was emitted at the end of the queue while playback is not paused
- **THEN** both `JustAudioPlayerBackend` and `SoLoudPlayerBackend` advance to and play the newly appended segment instead of remaining stalled at EOF

### Requirement: True pause, resume, pitch-preserving speed, and real position clock
The audio player backend SHALL support `pause()` and `resume()` preserving the exact intra-utterance millisecond position, adjust speed between `0.8x` and `2.0x` without altering vocal pitch, and emit a real-time `(activeSegmentId, positionMs, durationMs)` stream.

#### Scenario: Pausing and resuming mid-utterance
- **WHEN** `pause()` is called during playback and `resume()` is called afterward
- **THEN** audio output suspends immediately and resumes from the exact paused millisecond offset rather than restarting the utterance

#### Scenario: Changing speed during active playback
- **WHEN** `setSpeed` is called with a value between `0.8` and `2.0`
- **THEN** playback rate changes without shifting pitch and real-time position events reflect the current segment offset

### Requirement: Millisecond offset seeking across queued files and chapter archives
The audio player backend SHALL support seeking to a target `(segmentIndex, offsetMs)` inside a multi-file playlist or a target millisecond offset inside a single merged chapter WAV archive.

#### Scenario: Seeking within a queued utterance or chapter archive
- **WHEN** a seek is requested for an already-queued segment or an active chapter WAV archive at `offsetMs`
- **THEN** the player jumps directly to that millisecond offset without reloading or re-synthesizing audio

### Requirement: Live chunked s16le PCM BufferStream playback in SoLoudPlayerBackend
`SoLoudPlayerBackend` SHALL support queuing and playing live chunked mono `s16le` PCM streams via `SoLoud.setBufferStream` (`BufferingType.preserved`, `BufferType.s16le`, `Channels.mono`), feeding aligned chunks via `addAudioDataStream`, marking completion via `setDataIsEnded`, applying `signalsmith-stretch` speed scaling (`0.8x–2.0x`), preserving pause/resume and real-time `PlaybackPositionSnapshot` emission, and disposing stream sources cleanly on completion, seek, or stop.

#### Scenario: Playing a live PCM stream with speed scaling and pause/resume
- **WHEN** a live `s16le` PCM stream item starts in `SoLoudPlayerBackend` and the user adjusts speed between `0.8x` and `2.0x` or toggles pause/resume mid-stream
- **THEN** audio begins playing as initial chunks arrive, `pitchShiftFilter.timeStretch` maintains pitch across speed changes, `pause()`/`play()` suspend and resume at the current stream position, and `PlaybackPositionSnapshot` emits real-time progress

#### Scenario: Cancelling or completing a live PCM stream cleans up resources
- **WHEN** the PCM stream completes and finishes playing or the user calls `stop()` or `seek()` mid-stream
- **THEN** `setDataIsEnded` is called on natural stream end, any active stream subscription is cancelled immediately on stop/seek, and the `AudioSource` is disposed without leaking native memory
