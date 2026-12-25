# Proposal

## Why

Onas currently carries two redundant audio playback backends (`just_audio` + `media_kit` and `flutter_soloud`), increasing native bundle size and maintenance complexity across platforms while preventing unified multi-voice mixing. Standardizing strictly on `flutter_soloud` enables a lightweight, 100% offline background music (BGM) capability that loops `.ogg` and `.mp3` ambient tracks alongside audiobook narration inside a single mixer without affecting TTS pitch/speed scaling or adding a second audio engine.

## What Changes

- **BREAKING**: Remove `just_audio`, `just_audio_media_kit`, `media_kit_libs_windows_audio`, and `media_kit_libs_linux` dependencies from `apps/onas_app/pubspec.yaml`, and remove `JustAudioMediaKit.ensureInitialized()` from `apps/onas_app/lib/main.dart`.
- **BREAKING**: Remove `AudioPlayerEngine`, `JustAudioPlayerBackend`, and `SwitchableAudioPlayerBackend` from `apps/onas_app/lib/services/audio_player_backend.dart`, keeping the mockable `AudioPlayerBackend` contract implemented solely by `SoLoudPlayerBackend` (plus test fakes/mocks).
- Remove the runtime `BACKEND PHÁT ÂM THANH` switcher UI from `VoicesEngineScreen`, remove `audioPlayerEngine` read/write logic from `AudiobookRepository` (leaving any legacy key in Drift's `AppSettings` table safely ignored with no schema migration), and update `PocHomeScreen`, `PlayerController`, and `TtsController` to target `SoLoudPlayerBackend` directly.
- Add an **offline user-imported background music (BGM)** capability supporting both **`.ogg`** and **`.mp3`** audio files (keeping the open-source repository free of copyrighted audio assets):
  - Use existing `file_picker` (`^10.1.2`) and `path_provider` (`^2.1.5`) dependencies to let users import local `.ogg` / `.mp3` files into private app storage (`<app_support_dir>/bgm/`) and delete imported tracks.
  - Persist imported track metadata (`bgmLibraryJson`) and global playback settings (`bgmEnabled`, `bgmTrackId`, `bgmVolume`) in Drift's existing key-value `AppSettings` table (no DB schema migration required).
  - Add a mockable `BackgroundMusicService` contract with a `SoLoudBackgroundMusicService` implementation that plays a looping voice on `SoLoud.instance` via `loadFile(..., mode: LoadMode.disk)` with independent volume (`0.0–1.0`, default `0.2`), smooth fade-in/fade-out (`~400ms`), and zero `pitchShiftFilter` coupling so narration speed (`0.8x–2.0x`) never distorts BGM.
  - Add `BackgroundMusicController` coordinating global BGM state, import/delete actions, and `PlayerController` playback lifecycle synchronization (play, pause, stop, sleep timer, and `AudioSessionGuard` interruptions / noisy disconnects).
  - Add accessible `Nhạc nền` UI controls opening a bottom sheet (`Tắt`, imported tracks with delete buttons, `"+ Thêm nhạc nền"` import button, empty-library hint, and volume slider) in `EreaderAudioDock` (pill) and `EreaderCompactAudioFooter` (48×48dp icon button to avoid narrow-screen pill truncation).

## Capabilities

### New Capabilities
- `offline-background-music`: Cross-platform, offline user-imported BGM (`.ogg` and `.mp3`) looping playback mixed alongside narration on `SoLoud.instance`, with private app-storage import/delete, global persisted library/track/volume settings, fade transitions, narration-lifecycle synchronization, and accessible player UI controls.

### Modified Capabilities
- `flutter-file-based-audio-player`: Standardize exclusively on `SoLoudPlayerBackend` (`flutter_soloud` with `signalsmith-stretch`), removing `JustAudioPlayerBackend`, `SwitchableAudioPlayerBackend`, `AudioPlayerEngine` runtime switching, and `just_audio` / `media_kit` dependencies.
- `audio-player-controls-ux`: Add an accessible `Nhạc nền` trigger and modal bottom sheet (track selector + volume slider) to the E.reader audio dock and compact footer.

## Impact

- **Knowledge Base & Architecture**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md` (audio playback remains 100% in Flutter; `crates/onas-core` and `audio.cpp` C ABI `>= 0.5.0` contracts are **not affected**). Native Assets CI/CD pipeline (`knowledge/devops/cicd-native-assets.md`) is **not affected** (`hook/build.dart` unchanged). Update `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/log.md` upon apply/archive.
- **Dependencies (`apps/onas_app/pubspec.yaml`)**: Remove `just_audio`, `just_audio_media_kit`, `media_kit_libs_windows_audio`, `media_kit_libs_linux`; do **not** declare bundled `assets/audio/bgm/` assets (no new dependencies needed — `file_picker` and `path_provider` are already present).
- **Flutter Code (`apps/onas_app/lib/`)**:
  - Modified: `main.dart`, `services/audio_player_backend.dart`, `controllers/player_controller.dart`, `controllers/tts_controller.dart`, `data/audiobook_repository.dart`, `screens/voices_engine_screen.dart`, `screens/poc_home_screen.dart`, `widgets/player_sheets.dart`, `screens/onas_shell_screen.dart` / `screens/reader_screen.dart`.
  - New: `services/background_music_service.dart`, `controllers/background_music_controller.dart`, `models/bgm_track.dart`, `services/bgm_library_store.dart` (copy/delete imported `.ogg`/`.mp3` files under `<app_support_dir>/bgm/`).
- **Tests (`apps/onas_app/test/`)**: Update `audio_player_backend_test.dart`, `player_controller_test.dart`, `poc_home_screen_test.dart`, `responsive_shell_test.dart`, `audiobook_repository_test.dart`, `soloud_pcm_stream_backend_test.dart`; add unit & widget tests for `BackgroundMusicController`, `SoLoudBackgroundMusicService` (with injectable fake/wrapper), and the `Nhạc nền` sheet/controls.
- **OpenSpec Consistency Note**: `openspec/specs/windows-native-smtc/spec.md` mentions `either SoLoud or just_audio` in descriptive prose; its behavioral requirements remain valid with SoLoud-only and do not need a breaking delta unless tightened later.
- **No Rust / DB Schema Changes**: Zero changes to `crates/onas-core`, FRB generated bindings, or Drift table schemas (`AppSettings` already stores arbitrary key-value pairs).
