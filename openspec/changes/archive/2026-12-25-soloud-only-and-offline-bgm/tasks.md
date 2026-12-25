# Tasks

## 1. Remove `just_audio` & Standardize on `SoLoudPlayerBackend`

- [x] 1.1 Remove `just_audio`, `just_audio_media_kit`, `media_kit_libs_windows_audio`, and `media_kit_libs_linux` from `apps/onas_app/pubspec.yaml`, remove `JustAudioMediaKit.ensureInitialized()` from `apps/onas_app/lib/main.dart`, and verify dependency resolution succeeds (`flutter pub get` in `apps/onas_app`).
- [x] 1.2 Remove `AudioPlayerEngine`, `JustAudioPlayerBackend`, and `SwitchableAudioPlayerBackend` from `apps/onas_app/lib/services/audio_player_backend.dart` while keeping the mockable `AudioPlayerBackend` contract and data types; add a lightweight shared SoLoud initialization guard helper so narration and BGM cannot double-initialize `SoLoud.instance`, and verify with `dart analyze` in `apps/onas_app`.
- [x] 1.3 Update `apps/onas_app/lib/main.dart`, `apps/onas_app/lib/controllers/player_controller.dart`, `apps/onas_app/lib/controllers/tts_controller.dart`, `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, and `apps/onas_app/lib/screens/poc_home_screen.dart` to wire `SoLoudPlayerBackend` directly and drop `audioPlayerEngine` switching/UI/read-write logic (silently ignoring any legacy `audioPlayerEngine` key in Drift `AppSettings`); verify no references to `just_audio`, `JustAudioPlayerBackend`, `AudioPlayerEngine`, or `SwitchableAudioPlayerBackend` remain under `apps/onas_app/lib/`.
- [x] 1.4 Update affected unit and widget tests (`audio_player_backend_test.dart`, `player_controller_test.dart`, `poc_home_screen_test.dart`, `responsive_shell_test.dart`, `audiobook_repository_test.dart`, `soloud_pcm_stream_backend_test.dart`) to target `SoLoudPlayerBackend` / fake `AudioPlayerBackend` and verify `dart analyze` and `flutter test` pass in `apps/onas_app` (note: `crates/onas-core` is untouched; `cargo test` not required for this Dart-only group).

## 2. Offline User-Imported BGM Storage, Persistence & Mixer Service

- [x] 2.1 Remove `assets/audio/bgm/` declaration from `apps/onas_app/pubspec.yaml` and unused bundled directory; update `apps/onas_app/lib/models/bgm_track.dart` to store local `filePath` with `toJson`/`fromJson` serialization and `isSupportedBgmPath` (`.ogg`/`.mp3`), and add `BgmLibraryStore` in `apps/onas_app/lib/services/bgm_library_store.dart` to copy imported files into `<app_support_dir>/bgm/` and delete them cleanly. Verify with unit tests in `test/background_music_test.dart` covering format validation, JSON round-trip, copy, and delete.
- [x] 2.2 Add `bgmLibraryJson` (default empty list) persistence alongside `bgmEnabled`, `bgmTrackId`, and `bgmVolume` in `PersistedAppSettings` and `AudiobookRepository` in `apps/onas_app/lib/data/audiobook_repository.dart` without changing Drift table schemas; extend `audiobook_repository_test.dart` to verify full library + settings round-trip and run `dart analyze` and `flutter test test/audiobook_repository_test.dart`.
- [x] 2.3 Switch `SoLoudBackgroundMusicService` in `apps/onas_app/lib/services/background_music_service.dart` from `loadAsset` to `SoLoud.instance.loadFile(track.filePath, mode: LoadMode.disk)`, keeping `setLooping(handle, true)`, independent `setVolume`/`fadeVolume`, previous-`AudioSource` disposal, zero `pitchShiftFilter` coupling, no `deinit()` on dispose, and graceful error handling for missing/unreadable `.ogg`/`.mp3` files; verify with `dart analyze`.
- [x] 2.4 Update `BackgroundMusicController` in `apps/onas_app/lib/controllers/background_music_controller.dart` to manage a mutable imported track list loaded from `AudiobookRepository`, add `importTrackFromPicker()` / `importTrackFromPath()` (via injectable hooks for testing) and `deleteTrack(id)` (stopping/disabling safely when deleting the active track), and wire restored `bgmLibrary` in `apps/onas_app/lib/main.dart`; update `test/background_music_test.dart` and verify with `dart analyze` and `flutter test test/background_music_test.dart`.

## 3. Player UI Controls & Accessibility

- [x] 3.1 Update `_showBackgroundMusicSheet` in `apps/onas_app/lib/widgets/player_sheets.dart` to include a `"+ Thêm nhạc nền"` import button (invoking `importTrackFromPicker()`), a trailing `>= 48x48dp` delete `IconButton` on each imported track tile, and empty-library guidance copy (no bundled assets messaging), keeping the `EreaderAudioDock` pill and compact `360dp` `EreaderCompactAudioFooter` icon button and all a11y fixes intact.
- [x] 3.2 Update widget tests in `apps/onas_app/test/background_music_test.dart` to cover importing a track, deleting the active track, unsupported-file error display, expanded dock, compact `360dp` footer (no overflow), and run `dart analyze`, `flutter test`, and `flutter_a11y_agent` review on the updated bottom sheet.

## 4. Integration & Documentation

- [x] 4.1 Manually verify on device/desktop by importing real `.ogg` and `.mp3` files via `"+ Thêm nhạc nền"`, confirming concurrent narration + BGM mixing, `0.8x–2.0x` narration speed isolation, looping, fade-out on pause/sleep timer, `AudioSessionGuard` interruption handling, restart persistence, and active-track deletion.
- [x] 4.2 Update `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/log.md` to reflect user-imported local BGM (`<app_support_dir>/bgm/` via `file_picker` + `SoLoud.loadFile`), then run full verification (`dart analyze` and `flutter test` in `apps/onas_app`).

## Workflow follow-up

- Run `openspec archive soloud-only-and-offline-bgm` once implementation and verification are complete.
- Confirm the synced specs (`flutter-file-based-audio-player`, `audio-player-controls-ux`, `offline-background-music`) and `knowledge/log.md` reflect the final state.
