# Tasks

## 1. Remove `smtc_windows` dependency and prepare runner build

- [x] 1.1 Remove `smtc_windows` from `apps/onas_app/pubspec.yaml` and run `flutter pub get` (`BypassSandbox: true`) so `generated_plugins.cmake` / `generated_plugin_registrant.cc` no longer pull `cargokit` SMTC.
- [x] 1.2 Add `windowsapp.lib` / `runtimeobject.lib` linkage and `smtc_bridge.h` / `smtc_bridge.cpp` to `apps/onas_app/windows/runner/CMakeLists.txt` (verified when `flutter build windows --debug` compiles runner cleanly).

## 2. Native Win32 `SmtcBridge` (`GetForWindow`) in `windows/runner/`

- [x] 2.1 Implement `apps/onas_app/windows/runner/smtc_bridge.h` and `smtc_bridge.cpp` using WRL/WinRT COM (`ISystemMediaTransportControlsInterop::GetForWindow(HWND)`), handling `updateMetadata` (with safe local `file://` thumbnail fallback), `clearMetadata`, `updateConfig`, `setPlaybackStatus`, `updateTimeline`, `dispose`, and posting `ButtonPressed` / `PlaybackPositionChangeRequested` callbacks back to the UI thread via `FlutterWindow`'s `HWND` message loop (`WM_APP`).
- [x] 2.2 Wire `SmtcBridge` lifecycle into `apps/onas_app/windows/runner/flutter_window.h` and `flutter_window.cpp` (`OnCreate`, `MessageHandler`, `OnDestroy`) and verify compilation with `flutter build windows --debug` (`BypassSandbox: true`).

## 3. Dart `SmtcWindowsBridge` MethodChannel migration & unit tests

- [x] 3.1 Refactor `SmtcWindowsBridge` in `apps/onas_app/lib/services/desktop_media_controls_bridge.dart` to use `MethodChannel('com.onas.onas_app/smtc')` (with an injectable transport/channel for tests), handle `onButtonPressed` and `onPlaybackPositionChangeRequested` (`seekToChapterPositionMs`), and remove `SMTCWindows.initialize()` from `apps/onas_app/lib/main.dart`.
- [x] 3.2 Update `apps/onas_app/test/onas_audio_handler_test.dart` to test `SmtcWindowsBridge` over mock `MethodChannel` calls (metadata, thumbnail URI formatting, config, playback status, timeline drift, button commands, and seek requests) and verify `dart analyze` + `flutter test` (`BypassSandbox: true`).

## 4. End-to-end verification & knowledge log

- [x] 4.1 Run `cargo test`, `dart analyze`, `flutter test`, `flutter build windows --debug`, and `flutter build windows --release`, then launch `Release\onas_app.exe` and verify via `GlobalSystemMediaTransportControlsSessionManager` (and user Quick Settings `Win + A` check) that Windows 11 registers Onas's SMTC session on both `SoLoud` and `just_audio`.
- [x] 4.2 Update `knowledge/log.md` and `knowledge/architecture/monorepo-flutter-rust.md` if needed to record the native Win32 `GetForWindow` SMTC bridge decision.
