# Proposal

## Why

Field testing on Android 16 (LineageOS vs. Vivo OriginOS) and desktop surfaced four polish and UX gaps: the app exposes a placeholder multi-voice selector (`kOnasVoicePresets`) even though only one voice exists; Vivo OriginOS hides the `AudioService` media notification because `POST_NOTIFICATIONS` is never requested at runtime and `AudioServiceConfig` lacks a monochrome small icon; mobile/desktop launches wait until the user opens the Engine tab or presses Play instead of auto-initializing when assets are already ready; and the circular transport buttons and `-15`/`+15` badges in `FullPlayerView` are visibly misaligned.

## What Changes

- **Remove placeholder voice selection UI**: Remove the Voice action tile and `_showVoiceSheet` from `FullPlayerView` (`apps/onas_app/lib/widgets/player_sheets.dart`) and the `GIỌNG ĐỌC MẶC ĐỊNH` preset selector from `VoicesEngineScreen` (`apps/onas_app/lib/screens/voices_engine_screen.dart`), keeping the single built-in voice (`Ngọc Huyền`) internally.
- **Fix Android 13–16 OEM (OriginOS) media notification**: Request `POST_NOTIFICATIONS` at runtime on Android 13+ (`API >= 33`) in `MainActivity.kt` and configure a monochrome vector `drawable/ic_stat_onas.xml` as `androidNotificationIcon` in `AudioServiceConfig` (`apps/onas_app/lib/main.dart`).
- **Auto-initialize TTS engine on startup when assets are ready**: Check `TtsAssetManager.checkAssets()` in the background after app startup (`OnasShellScreen` / `TtsController`) and automatically initialize the local TTS engine when all 4 VieNeu-TTS v3 Turbo files are already present (without auto-downloading missing assets).
- **Align circular transport & skip-15 buttons in `FullPlayerView`**: Fix the `Stack` size jump (`72x72`) around the center Play/Pause button, use uniform `48x48` `IconButton.outlined` sizing in a centered `Row`, and center the `15` label inside `_SkipBadgeIcon` without a square background box clipping the circle border.

## Capabilities

### New Capabilities

(None)

### Modified Capabilities

- `audio-player-controls-ux`: Update `FullPlayerView` Action Dock to 3 tiles (Speed, Sleep Timer, Offline Pin — removing Voice) and enforce centered alignment of circular transport and `-15`/`+15` badge controls.
- `library-and-reader-ui`: Remove the placeholder voice selector from `FullPlayerView` and `VoicesEngineScreen`.
- `os-media-controls-and-background-audio`: Require runtime `POST_NOTIFICATIONS` permission request on Android 13+ and a monochrome `androidNotificationIcon` for OEM Android 16 (OriginOS) media notifications.
- `tts-asset-management`: Add background auto-initialization on app launch when required TTS assets are already ready on disk.

## Impact

- **Affected code**: `apps/onas_app/lib/widgets/player_sheets.dart`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, `apps/onas_app/lib/screens/onas_shell_screen.dart`, `apps/onas_app/lib/controllers/tts_controller.dart`, `apps/onas_app/lib/main.dart`, `apps/onas_app/android/app/src/main/kotlin/com/onas/onas_app/MainActivity.kt`, `apps/onas_app/android/app/src/main/res/drawable/ic_stat_onas.xml`, and widget/unit tests.
- **Architecture & C ABI**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/design/ui-responsive-system.md`. Does **not** modify `crates/onas-core` or the `audio.cpp` C ABI (`>= 0.5.0`).
