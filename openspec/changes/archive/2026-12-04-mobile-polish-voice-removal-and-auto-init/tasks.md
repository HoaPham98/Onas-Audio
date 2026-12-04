# Tasks

## 1. Remove Placeholder Voice Selection & Align FullPlayerView Circular Buttons

- [x] 1.1 Remove the Voice Action Dock tile, `_showVoiceSheet`, and `_shortVoiceLabel` from `apps/onas_app/lib/widgets/player_sheets.dart`, and remove the `GIỌNG ĐỌC MẶC ĐỊNH` preset selector from `apps/onas_app/lib/screens/voices_engine_screen.dart`.
- [x] 1.2 Align the 5 circular transport buttons in `FullPlayerView` (`apps/onas_app/lib/widgets/player_sheets.dart`) using a fixed `72x72` Play/Pause `Stack`, uniform `48x48` `IconButton.outlined` bounds in a centered `Row` (`FittedBox` fallback), and center `15` inside `_SkipBadgeIcon` without a square background box; update `apps/onas_app/test/responsive_shell_test.dart` and verify with `dart analyze` + `flutter test test/responsive_shell_test.dart` (`BypassSandbox: true`).

## 2. Android 13–16 (OriginOS) Media Notification Permission & Small Icon

- [x] 2.1 Add runtime `POST_NOTIFICATIONS` permission request (`Build.VERSION.SDK_INT >= 33`) in `apps/onas_app/android/app/src/main/kotlin/com/onas/onas_app/MainActivity.kt`, add monochrome vector icon `apps/onas_app/android/app/src/main/res/drawable/ic_stat_onas.xml`, and configure `androidNotificationIcon: 'drawable/ic_stat_onas'` in `AudioServiceConfig` (`apps/onas_app/lib/main.dart`). Verify Android debug APK build (`flutter build apk --debug`, `BypassSandbox: true`).

## 3. Background TTS Engine Auto-Initialization on App Startup

- [x] 3.1 Add `autoInitializeIfReady()` to `TtsController` (`apps/onas_app/lib/controllers/tts_controller.dart`) so it checks `assetManager.checkAssets()` and invokes `bootstrap()` only when all 4 files are already ready (never triggering an automatic download when missing), and invoke it in `OnasShellScreen.initState` (`apps/onas_app/lib/screens/onas_shell_screen.dart`).
- [x] 3.2 Add unit tests in `apps/onas_app/test/poc_home_screen_test.dart` (or `tts_asset_manager_test.dart`) covering `autoInitializeIfReady()` for both ready and missing asset states; verify with `dart analyze` + `flutter test` (`BypassSandbox: true`).

## 4. Accessibility Audit & Full Verification

- [x] 4.1 Run `flutter_a11y_agent` on updated `FullPlayerView` and `VoicesEngineScreen`, run `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `dart analyze`, `flutter test`, and `flutter build windows --release` (`BypassSandbox: true`), and update `knowledge/log.md`.
