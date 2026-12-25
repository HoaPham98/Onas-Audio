# Design

## Context

See [proposal.md](proposal.md) for motivation and scope.

Key repository facts shaping this design:
- `flutter_soloud` (`^5.4.3`) is already integrated via `SoLoudPlayerBackend` ([soloud_player_backend.dart](file:///D:/projects/onas-audio/apps/onas_app/lib/services/soloud_player_backend.dart)) and uses `SoLoud.instance` without calling `deinit()` in `dispose()`.
- `pitchShiftFilter.timeStretch` is attached per narration `AudioSource` / voice handle, so an independent BGM `AudioSource` playing on `SoLoud.instance` is naturally unaffected by `0.8x–2.0x` playback speed changes.
- `AudioSession` is configured with `AudioSessionConfiguration.speech()` in [main.dart](file:///D:/projects/onas-audio/apps/onas_app/lib/main.dart), and `AudioSessionGuard` ([audio_session_guard.dart](file:///D:/projects/onas-audio/apps/onas_app/lib/services/audio_session_guard.dart)) already centralizes interruption (`pause`/`duck`) and noisy-disconnect (`becomingNoisy`) handling across platforms.
- `AppSettings` in Drift ([onas_database.dart](file:///D:/projects/onas-audio/apps/onas_app/lib/data/onas_database.dart)) is a key-value table, so global BGM settings require no schema migration.
- `crates/onas-core`, FRB bindings, `hook/build.dart`, and `audio.cpp` C ABI `>= 0.5.0` remain completely untouched (aligned with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`).

## Goals / Non-Goals

**Goals:**
- Standardize 100% of audio playback in `apps/onas_app` on `flutter_soloud`, removing `just_audio`, `just_audio_media_kit`, `media_kit_libs_windows_audio`, and `media_kit_libs_linux`.
- Support user-imported offline `.ogg` and `.mp3` background music (BGM) files copied into private app storage (`<app_support_dir>/bgm/`) and mixed simultaneously alongside narration on `SoLoud.instance` without committing copyrighted audio to Git.
- Provide mockable Dart interfaces (`AudioPlayerBackend`, `BackgroundMusicService`, and `BgmLibraryStore` / picker hooks) so unit and widget tests execute fast without native audio plugins or OS dialogs.
- Persist global BGM library metadata and preferences (`bgmLibraryJson`, `bgmEnabled`, `bgmTrackId`, `bgmVolume`) in Drift `AppSettings` with no DB migration.
- Synchronize BGM playback seamlessly with narration play/pause/stop, sleep timer expiry, and `AudioSessionGuard` interruptions/headphone disconnects, with smooth fade transitions.
- Keep `Nhạc nền` UI controls accessible (`>= 48x48dp` targets, semantic labels, reduced-motion safe) on both expanded `EreaderAudioDock` and compact mobile `EreaderCompactAudioFooter`.

**Non-Goals:**
- Per-book BGM assignments (v1 uses global app-wide settings).
- Bundled copyrighted audio assets in Git or online/downloadable BGM catalogs.
- Standalone BGM playback mode independent of audiobook narration (paused narration pauses BGM in v1).
- Modifying `crates/onas-core`, `hook/build.dart`, or compiling `audio.cpp` from source.
- Support for `.m4a`/AAC BGM files (v1 explicitly targets `.ogg` and `.mp3`).

## Decisions

### 1. Single `SoLoud.instance` Mixer Architecture
```text
+-------------------------------------------------------------------+
|                        PlayerController                           |
|   (play, pause, stop, sleepTimer, AudioSessionGuard events)       |
+---------------------+-------------------------+-------------------+
                      |                         |
                      v                         v
+---------------------+----------+   +----------+-------------------+
| SoLoudPlayerBackend            |   | BackgroundMusicController    |
| (implements AudioPlayerBackend)|   | (enabled, trackId, volume)   |
| - narration WAV / PCM streams  |   +----------+-------------------+
| - pitchShiftFilter 0.8x-2.0x   |              |
+---------------------+----------+              v
                      |              +----------+-------------------+
                      |              | SoLoudBackgroundMusicService |
                      |              | (<app_support_dir>/bgm/*)    |
                      |              | - looping, volume, fade      |
                      |              | - NO pitchShiftFilter        |
                      +--------------+----------+-------------------+
                                     |
                                     v
                     +---------------+---------------+
                     |        SoLoud.instance        |
                     |   (shared engine, multi-voice)|
                     +-------------------------------+
```
- **Why**: One native audio engine means lower RAM/CPU footprint, zero competing platform media sessions, native seamless looping (`setLooping`), native volume fades (`fadeVolume`), and strict isolation of `pitchShiftFilter` to narration sources only.
- **Lifecycle safety**: `SoLoudPlayerBackend.dispose()` and `SoLoudBackgroundMusicService.dispose()` only stop and dispose their own handles/sources; neither calls `SoLoud.instance.deinit()` during normal app operation. Both serialize/guard `_ensureInitialized()` via `if (!_soloud.isInitialized) await _soloud.init(lowLatency: false);` (note: if concurrent initialization is possible, share a tiny `SoLoudInitializer` helper or in-flight `Future<void>`).
- **Alternative considered**: Running a second `just_audio` player dedicated to BGM. Rejected because the user opted to remove `just_audio` completely and running two engines increases bundle size and platform audio conflicts.

### 2. User-Imported Local BGM Storage & Dual Format Support (`.ogg` and `.mp3`)
- Keeping the repository open-source means zero copyrighted audio files are committed under `assets/audio/bgm/`. Remove the `assets/audio/bgm/` entry from `apps/onas_app/pubspec.yaml` and rely on `file_picker` (`^10.1.2`) + `path_provider` (`^2.1.5`), both already present in `pubspec.yaml`.
- Define an immutable `BgmTrack` model (`id`, `title`, `filePath`, optional `subtitle`) with `isSupportedBgmPath` accepting `.ogg` and `.mp3` extensions case-insensitively, plus JSON serialization (`toJson` / `fromJson`) for persistence in `AppSettings`.
- Add a lightweight mockable `BgmLibraryStore` helper (`importFromPath` / `deleteFile`) that:
  - Copies user-picked `.ogg` or `.mp3` files into `<app_support_dir>/bgm/<id>.<ext>` (ensuring playback survives app restarts and mobile scoped-storage expiry).
  - Derives a clean default display title from the original filename (without extension).
  - Deletes the copied file cleanly when the user removes a track.
- `SoLoudBackgroundMusicService` loads tracks via `SoLoud.instance.loadFile(track.filePath, mode: LoadMode.disk)` so longer compressed `.ogg`/`.mp3` loops stream smoothly from disk without decompressing entire tracks into RAM, then plays paused, enables `setLooping(handle, true)`, sets volume to `0.0`, unpauses, and fades to target volume.
- **Graceful empty-library & missing-file handling**: UI displays an empty-library guidance message with a `"+ Thêm nhạc nền"` button when no tracks exist; if a previously imported file is missing or unreadable on disk, `BackgroundMusicController` catches the error, surfaces a live-region error message, and leaves narration unaffected.
- **Alternative considered**: Bundling `.mp3`/`.ogg` files in Git or hosting them on a public release URL. Rejected because distributing non-CC0 audio in an open-source repo or public CDN violates redistribution rights; user import keeps the app legally clean while supporting any `.ogg`/`.mp3` file the user owns.

### 3. Removal of `just_audio` & Runtime Engine Switcher
- Remove `just_audio`, `just_audio_media_kit`, `media_kit_libs_windows_audio`, and `media_kit_libs_linux` from `apps/onas_app/pubspec.yaml`.
- Remove `JustAudioMediaKit.ensureInitialized()` from `main.dart`.
- Remove `AudioPlayerEngine`, `JustAudioPlayerBackend`, and `SwitchableAudioPlayerBackend` from `audio_player_backend.dart`; keep the abstract `AudioPlayerBackend` contract and data classes (`AudioQueueItem`, `PlaybackSegmentTag`, `PcmAudioStreamSpec`, `PlaybackPositionSnapshot`).
- Wire `SoLoudPlayerBackend` directly in `main.dart`, `PlayerController` default fallback, and `TtsController`.
- Remove the `BACKEND PHÁT ÂM THANH` chip group in `VoicesEngineScreen`, and render fixed `SoLoud` text in `PocHomeScreen`.
- Remove `audioPlayerEngine` property and read/write methods from `AudiobookRepository` / `PersistedAppSettings`. Any legacy `audioPlayerEngine` row remaining in Drift's `AppSettings` table is silently ignored (zero DB migration).

### 4. Global BGM Persistence & Narration Lifecycle Synchronization
- Persist four global keys in Drift `AppSettings`:
  - `bgmLibraryJson` (JSON array of imported `BgmTrack` entries, default `'[]'`)
  - `bgmEnabled` (`'true'` / `'false'`, default `false`)
  - `bgmTrackId` (nullable string, default `null`)
  - `bgmVolume` (double clamped `0.0–1.0`, default `0.2`)
- **Synchronization via `PlayerController` listener** (inside `BackgroundMusicController`, keeping `PlayerController` lean and decoupled):
  - Listen to `PlayerController`: derive `shouldPlayBgm = controller.isPlaying && _enabled && _selectedTrack != null`.
  - On `false -> true`: ensure track loaded, start/resume looping voice, and `fadeVolume` from `0.0` (or current level) to `_volume` over `400ms`.
  - On `true -> false` (user pause, explicit stop, chapter/book end, `Sleep Timer` expiry, or `AudioSessionGuard` pause on interruption/becomingNoisy): `fadeVolume` to `0.0` over `350ms`, then pause (or stop & keep handle ready for instant resume). Track a generation counter so rapid pause→resume cancels pending pause callbacks cleanly and never leaves audio stuck silent or orphaned!
  - On `setVolume(v)` while actively playing: apply `setVolume` immediately (cancelling any active fade timer) and persist debounced/on-commit to `AppSettings`.
  - On track switch while playing: fade out/stop previous handle, dispose previous `AudioSource` to prevent native memory leaks, load new `.ogg`/`.mp3` source, fade in to `_volume`.
  - On `Sleep Timer` expiry: `PlayerController` sets `_isPlaying = false` and calls `notifyListeners()`, which automatically triggers BGM fade-out & pause without tight coupling.

### 5. Responsive, Accessible UI Placement
- Create a shared `_showBackgroundMusicSheet(BuildContext, BackgroundMusicController)` modal bottom sheet matching the visual pattern of `_showPlaybackSpeedSheet` and `_showSleepTimerSheet` in `player_sheets.dart`:
  - Toggle/option `"Tắt"` plus a `ListTile` (`minTileHeight: 48`) for each imported track showing active checkmark and a trailing `>= 48x48dp` delete `IconButton`.
  - A prominent `"+ Thêm nhạc nền"` action button launching `file_picker` restricted to `.ogg` / `.mp3` files.
  - Volume slider (`0%–100%`, percentage readout, `Semantics(label: 'Âm lượng nhạc nền')`), disabled with explanatory hint when BGM is off or no track is selected.
  - Empty-library guidance hint when no tracks have been imported yet.
- Entry points:
  - `EreaderAudioDock` (Medium/Expanded/Foldable/Tabletop): add a 4th `_EreaderDockPill` (`Nhạc nền`) inside the existing `Wrap`.
  - `EreaderCompactAudioFooter` (Compact mobile): add a `>= 48x48dp` `IconButton` (`Icons.music_note_rounded` when active, `Icons.music_off_rounded` when off) beside the pills/timer so narrow `360dp` phones do not truncate text pills.
  - Optional mirror `ListTile` in `VoicesEngineScreen` (or inside Advanced Settings) opening the same sheet if helpful — keep minimal so E.reader remains the primary surface.
- Pass `BackgroundMusicController?` (optional parameter with safe null-handling) to `EreaderAudioDock`, `EreaderCompactAudioFooter`, and `OnasShellScreen` / `ReaderScreen` so existing widget tests stay easy to migrate without unnecessary boilerplate.

## Risks / Trade-offs

- **User deletes a track while it is actively playing** → `deleteTrack(id)` stops and unloads the active `AudioSource` first, disables BGM, persists updated `bgmLibraryJson` / `bgmEnabled` / `bgmTrackId`, and then deletes the copied file.
- **External file picker cancellation or unsupported extension** → Guard against `null` results and validate `.ogg`/`.mp3` extensions before copying; show an accessible error/live-region message without touching the current track.
- **Imported file manually deleted from app storage** → `SoLoud.loadFile` failure is caught in `BackgroundMusicController`, surfacing an informative error while narration keeps playing uninterrupted.
- **Rapid play/pause race condition with async fade-out** → Use a monotonic `_transitionGen` token in `BackgroundMusicController` / `SoLoudBackgroundMusicService` so a resume arriving mid-fade cancels the deferred pause/stop and fades cleanly back up to `_volume`.
- **Concurrent `SoLoud.instance.init()` from narration and BGM** → Guard initialization with a shared in-flight `Future<void>` check (`ensureSoLoudInitialized()`) so startup never double-initializes `SoLoud`.
- **Looping artifacts / MP3 encoder padding** → Note in UI/docs that `.ogg` Vorbis gives the cleanest seamless loops; both `.ogg` and `.mp3` are supported.
- **Removing `just_audio` loses fallback if a platform hits a SoLoud bug** → `SoLoudPlayerBackend` has already been the default engine and supports all features including live PCM streaming; run `flutter test`, `dart analyze`, and manual playback checks on target platforms before releasing.
- **Honor `SoLoud` `AudioSource` memory lifecycle** → Always dispose the previous BGM `AudioSource` when switching tracks, deleting the active track, or disposing `SoLoudBackgroundMusicService`. Use `LoadMode.disk` for `.ogg`/`.mp3` BGM files.

## Migration Plan

1. **Dependencies & Backend cleanup**: Remove `just_audio` / `media_kit` packages and `SwitchableAudioPlayerBackend` / `JustAudioPlayerBackend` / `AudioPlayerEngine`. Existing Drift `AppSettings` rows with key `audioPlayerEngine` remain harmlessly unused (no migration script needed).
2. **User-imported BGM subsystem**: Replace bundled `assets/audio/bgm/` with `BgmLibraryStore` (`<app_support_dir>/bgm/`), `bgmLibraryJson` persistence in `AppSettings`, `SoLoud.loadFile(..., mode: LoadMode.disk)`, `importTrack`/`deleteTrack` on `BackgroundMusicController`, and the `"+ Thêm nhạc nền"` / delete controls in `_showBackgroundMusicSheet`.
3. **Rollback**: Standard Git revert restores `just_audio` dependencies and removes BGM without impacting any Drift DB schema or cached audiobook WAV files.
