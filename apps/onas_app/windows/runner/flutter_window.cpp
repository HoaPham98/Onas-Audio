#include "flutter_window.h"

#include <commctrl.h>

#include <iterator>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT_PTR kAccessibilityGuardSubclassId = 0x4F4E4153;

// Guards against flutter/flutter#175041 / #195144 in Flutter 3.47.7:
// non-screen-reader background tools sending WM_GETOBJECT permanently enable
// AccessibilityBridge and trigger ui::AXTree null-parent dereferences.
bool ShouldAllowWindowsAccessibility() {
  wchar_t env_buf[4] = {};
  const DWORD env_len = GetEnvironmentVariableW(
      L"ONAS_ENABLE_WINDOWS_A11Y", env_buf,
      static_cast<DWORD>(std::size(env_buf)));
  if (env_len == 1 && env_buf[0] == L'1') {
    return true;
  }

  BOOL screen_reader_active = FALSE;
  if (SystemParametersInfoW(SPI_GETSCREENREADER, 0, &screen_reader_active, 0) &&
      screen_reader_active != FALSE) {
    return true;
  }

  return false;
}

LRESULT CALLBACK FlutterViewAccessibilityGuardProc(HWND hwnd, UINT message,
                                                   WPARAM wparam, LPARAM lparam,
                                                   UINT_PTR subclass_id,
                                                   DWORD_PTR /*ref_data*/) {
  if (message == WM_GETOBJECT && !ShouldAllowWindowsAccessibility()) {
    return DefWindowProcW(hwnd, message, wparam, lparam);
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, FlutterViewAccessibilityGuardProc, subclass_id);
  }
  return DefSubclassProc(hwnd, message, wparam, lparam);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  smtc_bridge_ = std::make_unique<SmtcBridge>(
      GetHandle(), flutter_controller_->engine()->messenger());
  smtc_bridge_->Initialize();
  flutter_view_hwnd_ = flutter_controller_->view()->GetNativeWindow();
  if (flutter_view_hwnd_ != nullptr) {
    SetWindowSubclass(flutter_view_hwnd_, FlutterViewAccessibilityGuardProc,
                      kAccessibilityGuardSubclassId, 0);
  }
  SetChildContent(flutter_view_hwnd_);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (smtc_bridge_) {
    smtc_bridge_->Dispose();
    smtc_bridge_.reset();
  }
  if (flutter_view_hwnd_ != nullptr) {
    RemoveWindowSubclass(flutter_view_hwnd_, FlutterViewAccessibilityGuardProc,
                         kAccessibilityGuardSubclassId);
    flutter_view_hwnd_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (smtc_bridge_) {
    std::optional<LRESULT> smtc_result =
        smtc_bridge_->HandleWindowMessage(message, wparam, lparam);
    if (smtc_result) {
      return *smtc_result;
    }
  }

  if (message == WM_GETOBJECT && !ShouldAllowWindowsAccessibility()) {
    return DefWindowProc(hwnd, message, wparam, lparam);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
