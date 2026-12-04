# Tasks

## 1. Agile WinRT Callbacks in Native `SmtcBridge`

- [x] 1.1 Update `apps/onas_app/windows/runner/smtc_bridge.cpp` so `add_ButtonPressed` and `add_PlaybackPositionChangeRequested` use `Microsoft::WRL::Callback<Microsoft::WRL::Implements<Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, ITypedEventHandler<...>, Microsoft::WRL::FtmBase>>` (agile across STA/MTA apartments), and add `OutputDebugStringA` diagnostics on inbound SMTC events (`ButtonPressed`, `HandleWindowMessage`). Verify compilation with `flutter build windows --debug` and `flutter build windows --release` (`BypassSandbox: true`).
- [x] 1.2 Review `apps/onas_app/lib/services/desktop_media_controls_bridge.dart` inbound `_handleNativeCall` / `_handleButtonName` logging and ensure `dart analyze` and `flutter test test/desktop_media_controls_bridge_test.dart` (`BypassSandbox: true`) pass.

## 2. Automated Windows WinRT SMTC Round-Trip Verification

- [x] 2.1 Create `scripts/test_windows_smtc.ps1` using WinRT `GlobalSystemMediaTransportControlsSessionManager` to locate `com.onas.onas_app`, print `CurrentSession` / metadata / controls, invoke `TryPlayAsync` and `TryPauseAsync` (plus optional `-TestMediaKey` `VK_MEDIA_PLAY_PAUSE` check when `com.onas.onas_app` is `CurrentSession`), and assert `PlaybackStatus` transitions within timeout.
- [x] 2.2 Run `scripts/test_windows_smtc.ps1` (`BypassSandbox: true`) against the newly built `onas_app.exe` with an active audiobook chapter playing/paused and confirm both `TryPlayAsync` (`Paused -> Playing`) and `TryPauseAsync` (`Playing -> Paused`) succeed.

## 3. Full Verification & Knowledge Log

- [x] 3.1 Run `cargo test --manifest-path crates/onas-core/Cargo.toml` (`BypassSandbox: false`), `dart analyze`, `flutter test`, and `flutter build windows --release` (`BypassSandbox: true`), and record the verified SMTC fix and E2E script in `knowledge/log.md`.
