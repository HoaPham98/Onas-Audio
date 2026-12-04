# Design

## Context

See [proposal.md](proposal.md) for motivation. Currently in `apps/onas_app`:
- [`main.dart`](../../../apps/onas_app/lib/main.dart) initializes `JustAudioMediaKit.ensureInitialized()` and calls `AudioSession.instance.configure(const AudioSessionConfiguration.speech())`, but does not subscribe to `interruptionEventStream` or `becomingNoisyEventStream`.
- [`JustAudioPlayerBackend`](../../../apps/onas_app/lib/services/audio_player_backend.dart) uses default `AudioPlayer()` (which enables `handleInterruptions: true` internally), whereas [`SoLoudPlayerBackend`](../../../apps/onas_app/lib/services/soloud_player_backend.dart) is FFI-only (`miniaudio`) and ignores `audio_session` events completely.
- [`PlayerController`](../../../apps/onas_app/lib/controllers/player_controller.dart) currently exposes relative seeking (`seekBySeconds(int)` -> `seekRelativeMs`) and sentence/chapter switching, but does not yet expose absolute millisecond chapter seeking (`seekToChapterPositionMs(int)`), which OS lock-screen and SMTC timeline scrubbers pass directly as absolute `Duration` offsets.
- Android (`AndroidManifest.xml`, `MainActivity.kt`), iOS (`Info.plist`), macOS, Windows, and Linux currently carry stock Flutter templates with no foreground service, `UIBackgroundModes`, `FileProvider`, or desktop SMTC/MPRIS integration.

Constraints from [`monorepo-flutter-rust.md`](../../../knowledge/architecture/monorepo-flutter-rust.md) and [`cicd-native-assets.md`](../../../knowledge/devops/cicd-native-assets.md):
- Zero changes to `crates/onas-core`, `audio.cpp` C ABI (`>= 0.5.0`), or `apps/onas_app/hook/build.dart` (do not compile `audio.cpp` from source).
- Must work identically across `JustAudioPlayerBackend` and `SoLoudPlayerBackend` via `SwitchableAudioPlayerBackend`.

## Goals / Non-Goals

**Goals:**
- Provide full cross-platform OS media controls and metadata (Android Notification/Lock Screen, iOS/macOS Control Center/Lock Screen, Windows SMTC, Linux MPRIS) using a single controller-level integration over `PlayerController`.
- Provide identical audio-focus, speech-friendly duck pause, and headphone/Bluetooth disconnect behavior across both `just_audio` and `SoLoud`.
- Ensure mobile background execution and internal cover-art sharing (`FileProvider` on Android) follow OS rules cleanly without `cpu_resource_fatal` or `FileUriExposedException`.

**Non-Goals:**
- Android Auto / Apple CarPlay hierarchical media-tree browsing (`AudioHandler.getChildren`) beyond single-book active playback controls (can extend `OnasAudioHandler` later without changing architecture).
- Modifying Rust thread scheduling or adding a separate TTS Android `WorkManager` download/pre-synthesis service (pre-synthesis of entire books is a separate feature).
- Removing either `just_audio` or `SoLoud` during this change (A/B parity is preserved).

## Architecture Overview

```text
+-----------------------------------------------------------------------------+
| OS MEDIA SURFACES                                                           |
|  Android (MediaSession / Foreground Notif)  |  iOS & macOS (MPNowPlaying)   |
|  Windows (SMTC Flyout & Media Keys)         |  Linux (D-Bus MPRIS)          |
+--------------------------------------+--------------------------------------+
                                       ^
                                       | MediaItem + throttled PlaybackState
                                       v
+-----------------------------------------------------------------------------+
| FLUTTER MEDIA SESSION & LIFECYCLE LAYER (new)                               |
|                                                                             |
|  OnasAudioHandler (BaseAudioHandler + SeekHandler)                          |
|   - Maps PlayerController state -> MediaItem & PlaybackState (>1.5s drift)  |
|   - Routes OS play/pause/rewind(-15s)/fastForward(+15s)/seek/skip/stop      |
|   - Resolves Android FileProvider content:// or desktop/Apple file:// art   |
|   - Optional DesktopMediaControlsBridge fallback if needed for SMTC         |
|                                                                             |
|  AudioSessionGuard                                                          |
|   - Listens to becomingNoisyEventStream -> immediate pause (no auto-resume) |
|   - Listens to interruptionEventStream -> speech-safe pause + guarded resume|
+--------------------------------------+--------------------------------------+
                                       |
                                       v
+-----------------------------------------------------------------------------+
| EXISTING PLAYBACK & TTS PIPELINE (unchanged boundaries)                     |
|  PlayerController (+ seekToChapterPositionMs)                               |
|    --> ChapterPlaybackCoordinator (seekToChapterMs + N=2 sliding prefetch)  |
|          --> SwitchableAudioPlayerBackend (just_audio [no auto-interrupt]   |
|                                            | SoLoud [FFI/signalsmith])      |
|          --> FrbSpeechEngineService -> crates/onas-core (1x TTS)            |
+-----------------------------------------------------------------------------+
```

## Decisions

### 1. Single-Isolate `audio_service` (`^0.18.18`) Over `PlayerController`
- **Choice**: Implement `OnasAudioHandler extends BaseAudioHandler with SeekHandler` listening to `PlayerController` (`ChangeNotifier`) rather than wrapping low-level `AudioPlayerBackend` directly.
- **Rationale**: In `audio_service >= 0.18`, the handler runs in the main Flutter isolate, eliminating `SendPort` serialization. Binding at the `PlayerController` layer gives automatic parity across `JustAudioPlayerBackend` and `SoLoudPlayerBackend` (including runtime engine switching in Settings), preserves chapter-level `chapter.wav` vs multi-utterance hybrid timelines, and keeps `skipToPrevious`/`skipToNext` mapped directly to chapters while `rewind`/`fastForward` trigger `seekBySeconds(±15)`.
- **Alternative Considered**: Wrapping `JustAudioPlayerBackend` internally with `just_audio_background`. Rejected because it leaves `SoLoudPlayerBackend`, Windows, Linux, and macOS uncovered and couples media-center logic to one engine.

### 2. Desktop Windows SMTC & Linux MPRIS Strategy (Federated + Clean Fallback)
- **Choice**: Prefer `audio_service`'s federated desktop implementations (`audio_service_win` for Windows SMTC and `audio_service_mpris` for Linux MPRIS) in `apps/onas_app/pubspec.yaml` so `OnasAudioHandler` drives all 5 desktop/mobile targets through one API. If `audio_service_win` fails Pub version resolution against Flutter `3.47.7` / `audio_service 0.18.x` or `media_kit`, isolate Windows SMTC behind a tiny `DesktopMediaControlsBridge` interface backed by `smtc_windows` (`^1.1.0`) wired directly to `PlayerController`.
- **Rationale**: Avoids blocking desktop support on upstream federated package churn while keeping all UI/controller callers identical.

### 3. Audiobook Control Layout, Absolute Seek, and `PlaybackState` Throttling
- **Choice**:
  - **Controls**: Include `MediaControl.rewind` (`rewindInterval: 15s`), `play`/`pause`, `MediaControl.fastForward` (`fastForwardInterval: 15s`), `skipToPrevious`, `skipToNext`, and `stop`, with `androidCompactActionIndices: const [0, 1, 2]` (`-15s`, `Play/Pause`, `+15s`).
  - **Absolute Chapter Seek**: Add `ChapterPlaybackCoordinator.seekToChapterMs({required int targetMs, required bool resumePlayback})` (reusing the same archive offset / hybrid-timeline segment resolution used by `seekRelativeMs`) and `PlayerController.seekToChapterPositionMs(int positionMs)` so `OnasAudioHandler.seek(Duration position)` jumps cleanly across both archived and uncached regions.
  - **Throttling**: Emit `playbackState` only when playing/paused, buffering/ready, speed, chapter index, active controls change, or `|actualPositionMs - expectedInterpolatedMs| > 1500 ms`, while `mediaItem` emits only when book/chapter/duration/art changes.
- **Rationale**: Prevents flooding platform channels every 80 ms while keeping lock-screen scrubbars smooth via OS-side interpolation (`updatePosition`, `updateTime`, `speed`).

### 4. Centralized `AudioSessionGuard` (Single Source of Truth)
- **Choice**: Pass `handleInterruptions: false` when constructing `AudioPlayer` inside `JustAudioPlayerBackend` and delegate all interruption & noisy handling to a standalone `AudioSessionGuard` wired in `main.dart`.
- **Policy**:
  - `becomingNoisy` -> call `pause()` if playing, clear transient-resume state (never auto-resume when headphones reconnect).
  - `interruption.begin` -> for both `AudioInterruptionType.pause` AND `AudioInterruptionType.duck` (speech content must not continue softly under navigation/prompts), pause if playing and set `_pausedByInterruption = true`; clear `_pausedByInterruption` immediately if user manually pauses or stops.
  - `interruption.end` -> resume only when `type == AudioInterruptionType.pause` and `_pausedByInterruption == true`.
- **Rationale**: Guarantees identical interruption behavior between `just_audio` and `SoLoud` without double-pausing or racing `just_audio`'s internal listener.

### 5. Native Platform Setup, Cover Artwork `FileProvider`, and Mobile Background Safety
- **Android**: Add `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, and `POST_NOTIFICATIONS` permissions; set `MainActivity` to extend `com.ryanheise.audioservice.AudioServiceActivity`; declare `com.ryanheise.audioservice.AudioService` (`foregroundServiceType="mediaPlayback"`), `MediaButtonReceiver`, and `androidx.core.content.FileProvider` (`file_paths.xml` covering `<files-path name="onas_covers" path="covers/" />` inside `ApplicationSupportDirectory`). Map `coverImagePath` on Android to `content://${applicationId}.fileprovider/onas_covers/<filename>` and on desktop/Apple to `Uri.file(path)`.
- **iOS & macOS**: Enable `UIBackgroundModes` -> `audio` in `ios/Runner/Info.plist`. Leverage the bounded `N = 2` serial prefetch loop from `pure-tts-core-and-flutter-player` (at `RTF ~0.3`, `SynthWorker` bursts stay well under iOS background `cpu_resource_fatal` watchdog thresholds because synthesis sleeps between lookahead fills) and clean up/release the media session via `WidgetsBindingObserver` on app detach or explicit `stop()`.

## Risks / Trade-offs

- **Windows `audio_service_win` vs `libmpv` (`media_kit`) SMTC interaction** → Verify during Windows desktop testing; if `just_audio_media_kit` competes with Windows SMTC keys or `audio_service_win` has Pub/CMake conflicts, switch cleanly to the `smtc_windows` `DesktopMediaControlsBridge` fallback without touching controllers.
- **Android 13+ notification permission (`POST_NOTIFICATIONS`)** → Without user opt-in on Android 13+, audio still plays in the foreground service but the media notification may stay hidden until granted; request/note runtime notification permission cleanly without blocking desktop/test builds.
- **iOS `cpu_resource_fatal` under very slow devices (`RTF > 0.7`)** → Bounded `N = 2` sliding lookahead + no concurrent prefetch already limits CPU duty cycle; if future iOS device profiling hits watchdog limits, a `setBackgroundThrottleDelay` can yield briefly between background utterances inside `ChapterPlaybackCoordinator`.
- **Android `FileProvider` authority mismatch if `applicationId` changes** → Use `${applicationId}.fileprovider` in `AndroidManifest.xml` and resolve package/authority dynamically or from known `com.onas.onas_app.fileprovider` with safe null fallback if cover URI generation fails.
