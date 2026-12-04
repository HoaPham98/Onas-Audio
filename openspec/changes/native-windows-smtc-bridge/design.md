# Design

## Context

See `proposal.md` for motivation. On Windows, `apps/onas_app/windows/CMakeLists.txt` compiles the runner with `cxx_std_17` and `_HAS_EXCEPTIONS=0`, and `FlutterWindow` (`apps/onas_app/windows/runner/flutter_window.cpp`) owns a top-level Win32 `HWND` (`GetHandle()`) and `flutter::FlutterViewController` (`engine()->messenger()`). Previously, `smtc_windows` (`1.1.0`) created a headless `Windows.Media.Playback.MediaPlayer` on a Rust background thread, which Windows 11 ignored in `GlobalSystemMediaTransportControlsSessionManager` and whose `cargokit` CMake script (`resolve_symlinks.ps1`) failed on `C:\Users\<user>\AppData` during `flutter build windows --debug`.

## Goals / Non-Goals

**Goals:**
- Bind `SystemMediaTransportControls` directly to `FlutterWindow::GetHandle()` via `ISystemMediaTransportControlsInterop::GetForWindow` on the Win32 STA UI thread.
- Use pure Win32 COM / WRL (`<windows.media.h>`, `<systemmediatransportcontrolsinterop.h>`, `<wrl.h>`, `windowsapp.lib` / `runtimeobject.lib`) with zero `<experimental/coroutine>` or C++/WinRT coroutine dependencies, keeping MSVC 14.51 + `_HAS_EXCEPTIONS=0` compatibility.
- Communicate with Dart over a single `flutter::MethodChannel` (`com.onas.onas_app/smtc`) so `SmtcWindowsBridge` remains testable in `flutter test` via an injectable `MethodChannel` / transport interface.
- Keep `crates/onas-core` and `audio.cpp` C ABI (`>= 0.5.0`) completely untouched (aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`).

**Non-Goals:**
- Modifying `OnasAudioHandler` on Android, iOS, macOS, or Linux.
- Packaging the app as MSIX (unpacked `.exe` must work directly for local `flutter run` / `flutter build windows`).

## Decisions

1. **In-runner `SmtcBridge` (`windows/runner/smtc_bridge.{h,cpp}`) over external pub plugin:**
   - *Rationale:* `FlutterWindow` already owns the `HWND` and `BinaryMessenger`. Putting `SmtcBridge` in `windows/runner/` avoids plugin scaffolding overhead and `cargokit` CMake hooks.
   - *Alternative considered:* Forking `audio_service_win` (`0.1.0`) to remove `<experimental/coroutine>` — rejected because maintaining a forked plugin repo is heavier than ~200 lines of self-contained WRL/COM in `windows/runner/`.

2. **WRL (`Microsoft::WRL::ComPtr` + `Callback<...>`) + WinRT ABI interfaces (`ABI::Windows::Media::ISystemMediaTransportControls`) instead of C++/WinRT projections:**
   - *Rationale:* `apps/onas_app/windows/CMakeLists.txt` sets `_HAS_EXCEPTIONS=0` and `/W4 /WX`, which conflicts with C++/WinRT's exception-throwing headers unless disabled per-target. WRL + `RoGetActivationFactory` + `WindowsCreateString` works natively with `_HAS_EXCEPTIONS=0`, `HRESULT` error handling, and `cxx_std_17`.

3. **Local cover thumbnail via `IStorageFileStatics::GetFileFromPathAsync` or `RandomAccessStreamReference::CreateFromFile` / `CreateFromUri`:**
   - *Rationale:* WinRT `RandomAccessStreamReference::CreateFromUri` accepts `file:///...` URIs (converted from local paths via `Uri.file(path, windows: true)` in Dart). If `CreateFromUri` returns an error for any path, C++ logs/ignores the thumbnail and still calls `DisplayUpdater::Update()` so title/artist/album never fail to publish.

4. **MethodChannel protocol (`com.onas.onas_app/smtc`):**
   - Dart -> C++: `updateMetadata({title, album, artist, thumbnailUri})`, `clearMetadata()`, `updateConfig({play, pause, stop, next, prev, fastForward, rewind})`, `setPlaybackStatus({status})`, `updateTimeline({startTimeMs, endTimeMs, positionMs})`, `dispose()`.
   - C++ -> Dart: `onButtonPressed({button})` (`play`, `pause`, `stop`, `next`, `previous`, `fast_forward`, `rewind`), `onPlaybackPositionChangeRequested({positionMs})`.

## Risks / Trade-offs

- **[Risk] Windows 11 thumbnail loading from local `file://` URI fails silently for some paths** → Mitigation: Isolate thumbnail attachment from text metadata updates; if `CreateFromUri` fails, publish title/album/artist anyway without failing `DisplayUpdater::Update()`.
- **[Risk] WinRT callbacks (`ButtonPressed`, `PlaybackPositionChangeRequested`) may fire on a COM MTA thread rather than the Flutter UI thread** → Mitigation: Post/dispatch MethodChannel invocations onto the Win32 `HWND` message loop (`PostMessage` custom `WM_APP` message to `FlutterWindow::MessageHandler`) so `MethodChannel::InvokeMethod` always runs on the Flutter platform thread.
- **[Risk] `FlutterWindow::OnDestroy()` tears down `FlutterViewController` while `SmtcBridge` holds `HWND` / messenger** → Mitigation: Unregister SMTC event tokens and destroy `SmtcBridge` in `FlutterWindow::OnDestroy()` before `flutter_controller_ = nullptr`.
