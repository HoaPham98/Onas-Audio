# Proposal

## Why

Onas now plays local WAV files and merged chapter archives cleanly across both `JustAudioPlayerBackend` and `SoLoudPlayerBackend` (`pure-tts-core-and-flutter-player`), but lacks operating-system media controls (Android Notification/Lock Screen, iOS/macOS Now Playing/Control Center, Windows SMTC, Linux MPRIS), Bluetooth/hardware media key routing, mobile background audio execution, and unified `audio_session` interruption handling across both playback backends. Adding full-platform media session and background playback support makes Onas usable as a real hands-free audiobook player across mobile and desktop.

## What Changes

- Add `audio_service` (`^0.18.18`) alongside desktop media-center bridges (`audio_service_win` / `smtc_windows` fallback for Windows SMTC, and `audio_service_mpris` for Linux MPRIS) to `apps/onas_app/pubspec.yaml`.
- Implement `OnasAudioHandler` (`BaseAudioHandler` with `SeekHandler`) over `PlayerController` so OS media centers publish chapter/book metadata, cover artwork (`artUri`), throttled timeline positions, and audiobook-first controls (`rewind -15s`, `play/pause`, `fastForward +15s`, `skipToPrevious`, `skipToNext`, `seek`, `setSpeed`) identically whether `just_audio` or `SoLoud` is active.
- Implement a centralized `AudioSessionGuard` subscribing to `audio_session`'s `interruptionEventStream` (speech-friendly pause on both `pause` and `duck`, with transient auto-resume only when not user-paused) and `becomingNoisyEventStream` (immediate pause without auto-resume on headphone/Bluetooth unplug), while disabling duplicate interruption handling in `JustAudioPlayerBackend` (`handleInterruptions: false`).
- Add `seekToChapterPositionMs(int positionMs)` to `PlayerController` and `ChapterPlaybackCoordinator` so Lock Screen / Notification / SMTC timeline scrubbing maps accurately onto both `chapter.wav` archives and hybrid utterance playlists.
- Configure native platform manifests and lifecycle hooks: Android (`AndroidManifest.xml` permissions for `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS`, `AudioService` + `MediaButtonReceiver`, `FileProvider` for internal cover art, and `MainActivity` extending `AudioServiceActivity`), iOS (`Info.plist` `UIBackgroundModes` -> `audio`), macOS Now Playing support, and Windows/Linux desktop media-control adapters plus `WidgetsBindingObserver` cleanup.

## Capabilities

### New Capabilities
- `os-media-controls-and-background-audio`: Cross-platform OS media center metadata/controls, audiobook `±15s` / chapter / scrubber actions, centralized `audio_session` interruption and noisy-disconnect handling, mobile foreground/background audio permissions & cover-art URI exposure, and testable Flutter interfaces independent of the active `AudioPlayerBackend`.

### Modified Capabilities
<!-- None of the currently archived capabilities in openspec/specs/ change requirements; all new media-session behavior is self-contained under os-media-controls-and-background-audio. -->

## Impact

- **Knowledge Base & Boundaries ([`monorepo-flutter-rust.md`](../../../knowledge/architecture/monorepo-flutter-rust.md), [`cicd-native-assets.md`](../../../knowledge/devops/cicd-native-assets.md), [`log.md`](../../../knowledge/log.md))**: Preserves the established monorepo architecture cleanly. **No architectural changes to `crates/onas-core` and no C ABI changes to `audio.cpp` (`>= 0.5.0`) or `apps/onas_app/hook/build.dart`**.
- **Flutter Layer (`apps/onas_app`)**:
  - `pubspec.yaml`: `audio_service`, `audio_service_win` (or `smtc_windows` adapter fallback), `audio_service_mpris`.
  - `lib/services/`: New `onas_audio_handler.dart`, `audio_session_guard.dart`, and `desktop_media_controls_bridge.dart` (if SMTC fallback is needed); minor update to `audio_player_backend.dart` (`handleInterruptions: false`).
  - `lib/controllers/` & `lib/main.dart`: Chapter-level absolute millisecond seek (`seekToChapterPositionMs`) and app-level `AudioService.init` / `AudioSessionGuard` / `WidgetsBindingObserver` wiring.
  - Platform configs: `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/onas/onas_app/MainActivity.kt`, `android/app/src/main/res/xml/file_paths.xml`, and `ios/Runner/Info.plist`.
  - Tests & Knowledge: Unit tests covering `OnasAudioHandler`, `AudioSessionGuard`, and `seekToChapterMs`, plus `knowledge/` sync.
