# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: Live chunked s16le PCM BufferStream playback in SoLoudPlayerBackend
`SoLoudPlayerBackend` SHALL support queuing and playing live chunked mono `s16le` PCM streams via `SoLoud.setBufferStream` (`BufferingType.preserved`, `BufferType.s16le`, `Channels.mono`), feeding aligned chunks via `addAudioDataStream`, marking completion via `setDataIsEnded`, applying `signalsmith-stretch` speed scaling (`0.8x–2.0x`), preserving pause/resume and real-time `PlaybackPositionSnapshot` emission, and disposing stream sources cleanly on completion, seek, or stop.

#### Scenario: Playing a live PCM stream with speed scaling and pause/resume
- **WHEN** a live `s16le` PCM stream item starts in `SoLoudPlayerBackend` and the user adjusts speed between `0.8x` and `2.0x` or toggles pause/resume mid-stream
- **THEN** audio begins playing as initial chunks arrive, `pitchShiftFilter.timeStretch` maintains pitch across speed changes, `pause()`/`play()` suspend and resume at the current stream position, and `PlaybackPositionSnapshot` emits real-time progress

#### Scenario: Cancelling or completing a live PCM stream cleans up resources
- **WHEN** the PCM stream completes and finishes playing or the user calls `stop()` or `seek()` mid-stream
- **THEN** `setDataIsEnded` is called on natural stream end, any active stream subscription is cancelled immediately on stop/seek, and the `AudioSource` is disposed without leaking native memory
