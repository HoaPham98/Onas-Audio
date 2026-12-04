# Proposal

## Why

On Windows 11, `smtc_windows` (`1.1.0`) creates a headless `Windows.Media.Playback.MediaPlayer` with no audio source and no bound window (`HWND`). Live WinRT checks (`GlobalSystemMediaTransportControlsSessionManager`) and user testing in Release mode confirmed that Windows 11 ignores this headless session (0 active SMTC sessions) and additionally breaks `flutter build windows --debug` in `cargokit` (`resolve_symlinks.ps1` failing on the hidden `AppData` folder). Replacing `smtc_windows` with an in-process Win32 C++/WinRT bridge bound directly to Flutter's top-level `HWND` via `ISystemMediaTransportControlsInterop::GetForWindow` restores Windows 11 Quick Settings / Lock Screen SMTC and fixes Debug builds for both `SoLoud` and `just_audio` backends.

## What Changes

- Remove the `smtc_windows` dependency from `apps/onas_app/pubspec.yaml` and its initialization from `apps/onas_app/lib/main.dart`.
- Add a native Win32 C++ SMTC bridge (`smtc_bridge.h` / `smtc_bridge.cpp`) inside `apps/onas_app/windows/runner/` registered on `FlutterWindow`'s `BinaryMessenger` via a `MethodChannel` (`com.onas.onas_app/smtc`).
- Bind `SystemMediaTransportControls` to `FlutterWindow`'s `HWND` on the STA UI thread using `ISystemMediaTransportControlsInterop::GetForWindow`, exposing metadata (`title`, `album`, `artist`, local cover thumbnail), transport button toggles, playback status, timeline properties, and button/seek callbacks back to Dart.
- Refactor `SmtcWindowsBridge` in `apps/onas_app/lib/services/desktop_media_controls_bridge.dart` to communicate over the `MethodChannel` (injectable for unit tests) while keeping the existing throttling, cover URI formatting, and transport command routing.

## Capabilities

### New Capabilities
- `windows-native-smtc`: Native Win32 `HWND`-bound Windows System Media Transport Controls bridge for unpackaged Flutter Windows desktop builds, supporting both `SoLoud` and `just_audio` audio engines without Rust/cargokit plugin overhead.

### Modified Capabilities
- None (no existing archived spec in `openspec/specs/` is modified; this supersedes the Windows SMTC implementation detail of `os-media-controls-and-background-audio`).

## Impact

- **Affected code**: `apps/onas_app/pubspec.yaml`, `apps/onas_app/lib/main.dart`, `apps/onas_app/lib/services/desktop_media_controls_bridge.dart`, `apps/onas_app/test/onas_audio_handler_test.dart`, and `apps/onas_app/windows/runner/` (`CMakeLists.txt`, `flutter_window.cpp`, `smtc_bridge.h`, `smtc_bridge.cpp`).
- **Architecture & C ABI**: Aligns with [monorepo-flutter-rust.md](file:///d:/projects/onas-audio/knowledge/architecture/monorepo-flutter-rust.md) and [cicd-native-assets.md](file:///d:/projects/onas-audio/knowledge/devops/cicd-native-assets.md); **no** changes to `crates/onas-core` or `audio.cpp` C ABI (`>= 0.5.0`).
- **Build & Tooling**: Eliminates `smtc_windows`'s `cargokit` CMake symlink script (`resolve_symlinks.ps1`), unblocking `flutter build windows --debug` and `flutter run -d windows`, and compiles cleanly under MSVC 14.51 (Visual Studio 18) without `<experimental/coroutine>`.
