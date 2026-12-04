# Proposal

## Why

Live WinRT `GlobalSystemMediaTransportControlsSessionManager` probing on Windows 11 confirmed that while outbound metadata and status updates from `onas_app.exe` reach Windows SMTC (`Status=Paused`, `Play=True`), inbound OS transport commands (`TryPlayAsync()` and media-flyout / media-key actions) return `True` from Windows yet fail to toggle `PlayerController`. Because `SmtcBridge` registers non-agile WRL `Callback<ITypedEventHandler<...>>` delegates on an STA thread without `FtmBase`, WinRT MTA transport threads fail to marshal `ButtonPressed` and `PlaybackPositionChangeRequested` back into the app, and we currently lack an automated Windows SMTC round-trip verification script.

## What Changes

- Make `SmtcBridge` (`apps/onas_app/windows/runner/smtc_bridge.cpp`) WinRT event delegates agile using `Microsoft::WRL::Implements<Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, ..., Microsoft::WRL::FtmBase>` for `ButtonPressed` and `PlaybackPositionChangeRequested`, and add `OutputDebugStringA` / `debugPrint` diagnostics on inbound SMTC dispatch.
- Add a Windows-native SMTC E2E verification script (`scripts/test_windows_smtc.ps1`) using WinRT `GlobalSystemMediaTransportControlsSessionManager` to verify session presence, metadata, transport controls, `TryPauseAsync()` / `TryPlayAsync()` / `TryFastForwardAsync()` / `TryRewindAsync()` round-trip state transitions, and optional `VK_MEDIA_PLAY_PAUSE` (`0xB3`) dispatch when `com.onas.onas_app` is the current session.

## Capabilities

### New Capabilities

(None)

### Modified Capabilities

- `windows-native-smtc`: Strengthen inbound SMTC transport reliability on Windows desktop (requiring agile WinRT event callbacks across STA/MTA apartments) and add an automated Windows WinRT SMTC round-trip verification requirement.

## Impact

- **Affected code**: `apps/onas_app/windows/runner/smtc_bridge.cpp`, `apps/onas_app/lib/services/desktop_media_controls_bridge.dart` (optional diagnostic logging), and new verification script `scripts/test_windows_smtc.ps1`.
- **Architecture & C ABI**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`. Does **not** modify `crates/onas-core` or the `audio.cpp` C ABI (`>= 0.5.0`).
