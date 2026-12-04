# Design

## Context

See `proposal.md` (`Why`). `apps/onas_app/windows/runner/main.cpp` initializes COM as `COINIT_APARTMENTTHREADED` (STA), and `SmtcBridge::Initialize()` (`apps/onas_app/windows/runner/smtc_bridge.cpp`) subscribes to `ISystemMediaTransportControls::add_ButtonPressed` and `ISystemMediaTransportControls2::add_PlaybackPositionChangeRequested` using `Microsoft::WRL::Callback<ITypedEventHandler<...>>`. Without `Microsoft::WRL::FtmBase` (`IAgileObject`), WRL creates non-agile STA-bound delegates that WinRT's MTA transport thread fails to marshal back into the runner, causing inbound OS commands (`TryPlayAsync()`, Flyout clicks, media keys) to be dropped silently even though `EnqueueEvent` already marshals to the UI thread via `queue_mutex_` + `PostMessage(hwnd_, kWmSmtcCallback, 0, 0)`.

## Goals / Non-Goals

**Goals:**
- Make `ButtonPressed` and `PlaybackPositionChangeRequested` WRL delegates agile (`FtmBase`) so WinRT invokes `EnqueueEvent` reliably across apartments on both `SoLoud` and `just_audio`.
- Add concise diagnostics (`OutputDebugStringA` / `debugPrint`) on inbound SMTC events to aid debugging.
- Provide a repeatable PowerShell WinRT probe/test script (`scripts/test_windows_smtc.ps1`) that validates outbound metadata/status and inbound `TryPlayAsync` / `TryPauseAsync` (and optional `VK_MEDIA_PLAY_PAUSE`) round-trip transitions against `onas_app.exe`.

**Non-Goals:**
- Changing `crates/onas-core` or `audio.cpp` C ABI (`>= 0.5.0`).
- Force-hijacking Windows `CurrentSession` away from other active media apps (e.g., Chrome/YouTube); Windows 11 assigns `CurrentSession` based on the most recent active audio/SMTC session.

## Decisions

1. **Agile WRL Delegates (`Implements<RuntimeClassFlags<ClassicCom>, ITypedEventHandler<...>, FtmBase>`)**
   - *Rationale*: `EnqueueEvent` is already thread-safe (`std::mutex` + `PostMessage` to `hwnd_`). Adding `FtmBase` lets WinRT invoke the lambda directly on its MTA callback thread without STA COM proxy marshaling.
   - *Alternative considered*: Moving `SmtcBridge` to a dedicated MTA thread or `C++/WinRT` `winrt::apartment_context` — rejected to keep the runner dependency-free (pure WRL + Windows SDK headers, MSVC 14.51+ compatible).

2. **PowerShell WinRT E2E Verification Script (`scripts/test_windows_smtc.ps1`)**
   - *Rationale*: `flutter test` runs in headless `flutter_tester.exe` without a Win32 `HWND` or Windows SMTC daemon. PowerShell + `System.Runtime.WindowsRuntime` can query `GlobalSystemMediaTransportControlsSessionManager` directly, send real OS transport calls (`TryPlayAsync`, `TryPauseAsync`, `TryFastForwardAsync`), and assert `PlaybackStatus` changes against the live `onas_app.exe` binary.

## Risks / Trade-offs

- **[Risk] Windows `CurrentSession` held by another app (e.g., Chrome) during hardware media-key tests** → `scripts/test_windows_smtc.ps1` targets the `com.onas.onas_app` session directly via `TryPlayAsync` / `TryPauseAsync` for deterministic verification, and checks/warns if `GetCurrentSession()` is another app before testing `VK_MEDIA_PLAY_PAUSE`.
- **[Risk] `MethodChannel::InvokeMethod` called from Win32 `MessageHandler` while Flutter engine is tearing down** → Guarded by `disposed_` and `OnDestroy()` cleanup before `flutter_controller_` reset.
