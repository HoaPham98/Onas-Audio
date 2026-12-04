#ifndef RUNNER_SMTC_BRIDGE_H_
#define RUNNER_SMTC_BRIDGE_H_

#include <windows.h>
#include <windows.media.h>
#include <wrl/client.h>

#include <deque>
#include <memory>
#include <mutex>
#include <optional>
#include <string>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

// Bridges Flutter MethodChannel ("com.onas.onas_app/smtc") with WinRT
// SystemMediaTransportControls bound directly to the top-level Win32 HWND
// via ISystemMediaTransportControlsInterop::GetForWindow.
class SmtcBridge {
 public:
  static constexpr UINT kWmSmtcCallback = WM_APP + 0x41;

  SmtcBridge(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~SmtcBridge();

  SmtcBridge(const SmtcBridge&) = delete;
  SmtcBridge& operator=(const SmtcBridge&) = delete;

  // Initializes WinRT SMTC for |hwnd| and registers the MethodChannel.
  bool Initialize();

  // Handles WM_APP + 0x41 posted from WinRT callback threads onto the UI thread.
  std::optional<LRESULT> HandleWindowMessage(UINT message, WPARAM wparam,
                                             LPARAM lparam);

  // Unregisters WinRT event handlers and releases COM interfaces.
  void Dispose();

 private:
  struct PendingEvent {
    std::string method;
    flutter::EncodableMap args;
  };

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HRESULT UpdateMetadata(const flutter::EncodableMap& args);
  HRESULT ClearMetadata();
  HRESULT UpdateConfig(const flutter::EncodableMap& args);
  HRESULT SetPlaybackStatus(const flutter::EncodableMap& args);
  HRESULT UpdateTimeline(const flutter::EncodableMap& args);

  void EnqueueEvent(std::string method, flutter::EncodableMap args);

  HWND hwnd_;
  flutter::BinaryMessenger* messenger_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  Microsoft::WRL::ComPtr<ABI::Windows::Media::ISystemMediaTransportControls>
      smtc_;
  Microsoft::WRL::ComPtr<ABI::Windows::Media::ISystemMediaTransportControls2>
      smtc2_;

  EventRegistrationToken button_token_{};
  EventRegistrationToken seek_token_{};
  bool has_button_token_ = false;
  bool has_seek_token_ = false;
  bool disposed_ = false;

  std::mutex queue_mutex_;
  std::deque<PendingEvent> event_queue_;
};

#endif  // RUNNER_SMTC_BRIDGE_H_
