#include "smtc_bridge.h"

#include <roapi.h>
#include <shobjidl.h>
#include <systemmediatransportcontrolsinterop.h>
#include <windows.foundation.h>
#include <windows.storage.streams.h>
#include <winstring.h>
#include <wrl/event.h>
#include <wrl/implements.h>

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <utility>

namespace {

using ABI::Windows::Foundation::IUriRuntimeClass;
using ABI::Windows::Foundation::IUriRuntimeClassFactory;
using ABI::Windows::Foundation::ITypedEventHandler;
using ABI::Windows::Foundation::TimeSpan;
using ABI::Windows::Media::IMusicDisplayProperties;
using ABI::Windows::Media::IMusicDisplayProperties2;
using ABI::Windows::Media::IPlaybackPositionChangeRequestedEventArgs;
using ABI::Windows::Media::ISystemMediaTransportControls;
using ABI::Windows::Media::ISystemMediaTransportControls2;
using ABI::Windows::Media::ISystemMediaTransportControlsButtonPressedEventArgs;
using ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater;
using ABI::Windows::Media::ISystemMediaTransportControlsTimelineProperties;
using ABI::Windows::Media::MediaPlaybackStatus;
using ABI::Windows::Media::MediaPlaybackType;
using ABI::Windows::Media::PlaybackPositionChangeRequestedEventArgs;
using ABI::Windows::Media::SystemMediaTransportControls;
using ABI::Windows::Media::SystemMediaTransportControlsButton;
using ABI::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs;
using ABI::Windows::Storage::Streams::IRandomAccessStreamReference;
using ABI::Windows::Storage::Streams::IRandomAccessStreamReferenceStatics;
using Microsoft::WRL::Callback;
using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::FtmBase;
using Microsoft::WRL::Implements;
using Microsoft::WRL::RuntimeClassFlags;

constexpr wchar_t kSmtcClassId[] = L"Windows.Media.SystemMediaTransportControls";
constexpr wchar_t kUriClassId[] = L"Windows.Foundation.Uri";
constexpr wchar_t kStreamRefClassId[] =
    L"Windows.Storage.Streams.RandomAccessStreamReference";
constexpr wchar_t kTimelineClassId[] =
    L"Windows.Media.SystemMediaTransportControlsTimelineProperties";

class ScopedHString {
 public:
  ScopedHString() = default;
  ~ScopedHString() { Reset(); }

  ScopedHString(const ScopedHString&) = delete;
  ScopedHString& operator=(const ScopedHString&) = delete;

  HRESULT SetUtf8(const std::string& utf8) {
    Reset();
    if (utf8.empty()) {
      return WindowsCreateString(L"", 0, &value_);
    }
    const int wide_len = MultiByteToWideChar(
        CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    if (wide_len <= 0) {
      return HRESULT_FROM_WIN32(GetLastError());
    }
    std::wstring wide(static_cast<size_t>(wide_len), L'\0');
    const int written = MultiByteToWideChar(
        CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(),
        wide_len);
    if (written <= 0) {
      return HRESULT_FROM_WIN32(GetLastError());
    }
    return WindowsCreateString(wide.c_str(), static_cast<UINT32>(written),
                               &value_);
  }

  HRESULT SetLiteral(const wchar_t* literal, UINT32 length) {
    Reset();
    return WindowsCreateString(literal, length, &value_);
  }

  HSTRING get() const { return value_; }

 private:
  void Reset() {
    if (value_ != nullptr) {
      WindowsDeleteString(value_);
      value_ = nullptr;
    }
  }

  HSTRING value_ = nullptr;
};

template <typename T, size_t N>
HRESULT GetActivationFactory(const wchar_t (&class_id)[N],
                             ComPtr<T>& factory) {
  ScopedHString h_class;
  HRESULT hr = h_class.SetLiteral(class_id, static_cast<UINT32>(N - 1));
  if (FAILED(hr)) return hr;
  return RoGetActivationFactory(h_class.get(),
                                IID_PPV_ARGS(factory.ReleaseAndGetAddressOf()));
}

std::string GetStringArg(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end() || it->second.IsNull()) return {};
  if (const auto* s = std::get_if<std::string>(&it->second)) {
    return *s;
  }
  return {};
}

bool GetBoolArg(const flutter::EncodableMap& args, const char* key,
                bool fallback) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end() || it->second.IsNull()) return fallback;
  if (const auto* b = std::get_if<bool>(&it->second)) {
    return *b;
  }
  return fallback;
}

int64_t GetInt64Arg(const flutter::EncodableMap& args, const char* key,
                    int64_t fallback = 0) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end() || it->second.IsNull()) return fallback;
  if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
    return *v64;
  }
  if (const auto* v32 = std::get_if<int32_t>(&it->second)) {
    return static_cast<int64_t>(*v32);
  }
  return fallback;
}

const char* ButtonToString(SystemMediaTransportControlsButton button) {
  switch (button) {
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Play:
      return "play";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Pause:
      return "pause";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Stop:
      return "stop";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Next:
      return "next";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Previous:
      return "previous";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_FastForward:
      return "fast_forward";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Rewind:
      return "rewind";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_Record:
      return "record";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_ChannelUp:
      return "channel_up";
    case ABI::Windows::Media::SystemMediaTransportControlsButton_ChannelDown:
      return "channel_down";
    default:
      return nullptr;
  }
}

MediaPlaybackStatus ParsePlaybackStatus(const std::string& status) {
  if (status == "playing") return ABI::Windows::Media::MediaPlaybackStatus_Playing;
  if (status == "paused") return ABI::Windows::Media::MediaPlaybackStatus_Paused;
  if (status == "stopped") return ABI::Windows::Media::MediaPlaybackStatus_Stopped;
  if (status == "changing") return ABI::Windows::Media::MediaPlaybackStatus_Changing;
  return ABI::Windows::Media::MediaPlaybackStatus_Closed;
}

}  // namespace

SmtcBridge::SmtcBridge(HWND hwnd, flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd), messenger_(messenger) {}

SmtcBridge::~SmtcBridge() { Dispose(); }

bool SmtcBridge::Initialize() {
  if (hwnd_ == nullptr || messenger_ == nullptr) return false;

  SetCurrentProcessExplicitAppUserModelID(L"com.onas.onas_app");

  ComPtr<ISystemMediaTransportControlsInterop> interop;
  HRESULT hr = GetActivationFactory(kSmtcClassId, interop);
  if (FAILED(hr)) {
    OutputDebugStringA("[OnasSMTC] RoGetActivationFactory failed\n");
    return false;
  }

  hr = interop->GetForWindow(hwnd_, IID_PPV_ARGS(&smtc_));
  if (FAILED(hr) || !smtc_) {
    OutputDebugStringA("[OnasSMTC] GetForWindow failed\n");
    return false;
  }

  smtc_->put_IsEnabled(TRUE);
  smtc_.As(&smtc2_);

  auto button_handler = Callback<Implements<
      RuntimeClassFlags<ClassicCom>,
      ITypedEventHandler<
          SystemMediaTransportControls*,
          SystemMediaTransportControlsButtonPressedEventArgs*>,
      FtmBase>>(
      [this](ISystemMediaTransportControls*,
             ISystemMediaTransportControlsButtonPressedEventArgs* args)
          -> HRESULT {
        if (args == nullptr) return S_OK;
        SystemMediaTransportControlsButton button{};
        if (SUCCEEDED(args->get_Button(&button))) {
          if (const char* name = ButtonToString(button)) {
            OutputDebugStringA("[OnasSMTC] ButtonPressed\n");
            flutter::EncodableMap payload;
            payload[flutter::EncodableValue("button")] =
                flutter::EncodableValue(std::string(name));
            EnqueueEvent("onButtonPressed", std::move(payload));
          }
        }
        return S_OK;
      });

  hr = smtc_->add_ButtonPressed(button_handler.Get(), &button_token_);
  if (SUCCEEDED(hr)) {
    has_button_token_ = true;
  } else {
    OutputDebugStringA("[OnasSMTC] add_ButtonPressed failed\n");
  }

  if (smtc2_) {
    auto seek_handler = Callback<Implements<
        RuntimeClassFlags<ClassicCom>,
        ITypedEventHandler<
            SystemMediaTransportControls*,
            PlaybackPositionChangeRequestedEventArgs*>,
        FtmBase>>(
        [this](ISystemMediaTransportControls*,
               IPlaybackPositionChangeRequestedEventArgs* args) -> HRESULT {
          if (args == nullptr) return S_OK;
          TimeSpan position{};
          if (SUCCEEDED(args->get_RequestedPlaybackPosition(&position))) {
            OutputDebugStringA("[OnasSMTC] PlaybackPositionChangeRequested\n");
            // WinRT TimeSpan is in 100-nanosecond ticks.
            const int64_t position_ms = position.Duration / 10000;
            flutter::EncodableMap payload;
            payload[flutter::EncodableValue("positionMs")] =
                flutter::EncodableValue(position_ms);
            EnqueueEvent("onPlaybackPositionChangeRequested",
                         std::move(payload));
          }
          return S_OK;
        });

    hr = smtc2_->add_PlaybackPositionChangeRequested(seek_handler.Get(),
                                                     &seek_token_);
    if (SUCCEEDED(hr)) {
      has_seek_token_ = true;
    } else {
      OutputDebugStringA(
          "[OnasSMTC] add_PlaybackPositionChangeRequested failed\n");
    }
  }

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger_, "com.onas.onas_app/smtc",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleMethodCall(call, std::move(result));
      });

  return true;
}

std::optional<LRESULT> SmtcBridge::HandleWindowMessage(UINT message,
                                                         WPARAM wparam,
                                                         LPARAM lparam) {
  if (message != kWmSmtcCallback) return std::nullopt;

  std::deque<PendingEvent> batch;
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    batch.swap(event_queue_);
  }

  if (!disposed_ && channel_) {
    for (auto& ev : batch) {
      OutputDebugStringA("[OnasSMTC] Dispatching to Dart\n");
      channel_->InvokeMethod(
          ev.method,
          std::make_unique<flutter::EncodableValue>(std::move(ev.args)));
    }
  }
  return 0;
}

void SmtcBridge::Dispose() {
  if (disposed_) return;
  disposed_ = true;

  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }

  if (smtc_) {
    if (has_button_token_) {
      smtc_->remove_ButtonPressed(button_token_);
      has_button_token_ = false;
    }
    if (smtc2_ && has_seek_token_) {
      smtc2_->remove_PlaybackPositionChangeRequested(seek_token_);
      has_seek_token_ = false;
    }
    smtc_->put_IsEnabled(FALSE);
  }

  smtc2_.Reset();
  smtc_.Reset();
}

void SmtcBridge::EnqueueEvent(std::string method, flutter::EncodableMap args) {
  if (disposed_ || hwnd_ == nullptr) return;
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    event_queue_.push_back(PendingEvent{std::move(method), std::move(args)});
  }
  PostMessage(hwnd_, kWmSmtcCallback, 0, 0);
}

void SmtcBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (disposed_ || !smtc_) {
    result->Error("SMTC_DISPOSED", "SMTC bridge is not active");
    return;
  }

  flutter::EncodableMap args;
  if (call.arguments() != nullptr && !call.arguments()->IsNull()) {
    if (const auto* map = std::get_if<flutter::EncodableMap>(call.arguments())) {
      args = *map;
    }
  }

  HRESULT hr = S_OK;
  const std::string& method = call.method_name();
  if (method == "updateMetadata") {
    hr = UpdateMetadata(args);
  } else if (method == "clearMetadata") {
    hr = ClearMetadata();
  } else if (method == "updateConfig") {
    hr = UpdateConfig(args);
  } else if (method == "setPlaybackStatus") {
    hr = SetPlaybackStatus(args);
  } else if (method == "updateTimeline") {
    hr = UpdateTimeline(args);
  } else if (method == "dispose") {
    Dispose();
    result->Success();
    return;
  } else {
    result->NotImplemented();
    return;
  }

  if (FAILED(hr)) {
    result->Error("SMTC_WINRT_ERROR",
                  "WinRT SMTC call failed for " + method);
    return;
  }
  result->Success();
}

HRESULT SmtcBridge::UpdateMetadata(const flutter::EncodableMap& args) {
  ComPtr<ISystemMediaTransportControlsDisplayUpdater> updater;
  HRESULT hr = smtc_->get_DisplayUpdater(&updater);
  if (FAILED(hr) || !updater) return hr;

  hr = updater->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);
  if (FAILED(hr)) return hr;

  ComPtr<IMusicDisplayProperties> music;
  hr = updater->get_MusicProperties(&music);
  if (FAILED(hr) || !music) return hr;

  const std::string title = GetStringArg(args, "title");
  const std::string album = GetStringArg(args, "album");
  const std::string artist = GetStringArg(args, "artist");
  const std::string thumb_uri = GetStringArg(args, "thumbnailUri");

  ScopedHString h_title;
  if (SUCCEEDED(h_title.SetUtf8(title))) {
    music->put_Title(h_title.get());
  }
  ScopedHString h_album;
  ComPtr<IMusicDisplayProperties2> music2;
  if (SUCCEEDED(h_album.SetUtf8(album)) &&
      SUCCEEDED(music.As(&music2)) && music2) {
    music2->put_AlbumTitle(h_album.get());
  }
  ScopedHString h_artist;
  if (SUCCEEDED(h_artist.SetUtf8(artist))) {
    music->put_Artist(h_artist.get());
  }

  if (!thumb_uri.empty()) {
    ComPtr<IUriRuntimeClassFactory> uri_factory;
    ComPtr<IUriRuntimeClass> uri;
    ScopedHString h_thumb;
    if (SUCCEEDED(h_thumb.SetUtf8(thumb_uri)) &&
        SUCCEEDED(GetActivationFactory(kUriClassId, uri_factory)) &&
        SUCCEEDED(uri_factory->CreateUri(h_thumb.get(), &uri))) {
      ComPtr<IRandomAccessStreamReferenceStatics> stream_statics;
      ComPtr<IRandomAccessStreamReference> stream_ref;
      if (SUCCEEDED(GetActivationFactory(kStreamRefClassId, stream_statics)) &&
          SUCCEEDED(stream_statics->CreateFromUri(uri.Get(), &stream_ref))) {
        updater->put_Thumbnail(stream_ref.Get());
      }
    }
  } else {
    updater->put_Thumbnail(nullptr);
  }

  return updater->Update();
}

HRESULT SmtcBridge::ClearMetadata() {
  ComPtr<ISystemMediaTransportControlsDisplayUpdater> updater;
  HRESULT hr = smtc_->get_DisplayUpdater(&updater);
  if (FAILED(hr) || !updater) return hr;
  hr = updater->ClearAll();
  if (FAILED(hr)) return hr;
  return updater->Update();
}

HRESULT SmtcBridge::UpdateConfig(const flutter::EncodableMap& args) {
  smtc_->put_IsEnabled(TRUE);
  smtc_->put_IsPlayEnabled(GetBoolArg(args, "playEnabled", true) ? TRUE
                                                                 : FALSE);
  smtc_->put_IsPauseEnabled(GetBoolArg(args, "pauseEnabled", true) ? TRUE
                                                                   : FALSE);
  smtc_->put_IsStopEnabled(GetBoolArg(args, "stopEnabled", true) ? TRUE
                                                                 : FALSE);
  smtc_->put_IsNextEnabled(GetBoolArg(args, "nextEnabled", false) ? TRUE
                                                                  : FALSE);
  smtc_->put_IsPreviousEnabled(GetBoolArg(args, "prevEnabled", false) ? TRUE
                                                                      : FALSE);
  smtc_->put_IsFastForwardEnabled(
      GetBoolArg(args, "fastForwardEnabled", true) ? TRUE : FALSE);
  smtc_->put_IsRewindEnabled(GetBoolArg(args, "rewindEnabled", true) ? TRUE
                                                                     : FALSE);
  return S_OK;
}

HRESULT SmtcBridge::SetPlaybackStatus(const flutter::EncodableMap& args) {
  const std::string status = GetStringArg(args, "status");
  return smtc_->put_PlaybackStatus(ParsePlaybackStatus(status));
}

HRESULT SmtcBridge::UpdateTimeline(const flutter::EncodableMap& args) {
  if (!smtc2_) return S_OK;

  const int64_t start_ms = GetInt64Arg(args, "startTimeMs", 0);
  const int64_t end_ms = GetInt64Arg(args, "endTimeMs", 0);
  const int64_t pos_ms = GetInt64Arg(args, "positionMs", 0);
  const int64_t safe_end_ms = end_ms < pos_ms ? pos_ms : end_ms;

  ComPtr<ISystemMediaTransportControlsTimelineProperties> props;
  ScopedHString h_class;
  HRESULT hr = h_class.SetLiteral(
      kTimelineClassId,
      static_cast<UINT32>((sizeof(kTimelineClassId) / sizeof(wchar_t)) - 1));
  if (FAILED(hr)) return hr;
  ComPtr<IInspectable> inspectable;
  hr = RoActivateInstance(h_class.get(), &inspectable);
  if (FAILED(hr) || !inspectable) return hr;
  hr = inspectable.As(&props);
  if (FAILED(hr) || !props) return hr;

  constexpr int64_t kTicksPerMs = 10000;
  props->put_StartTime(TimeSpan{start_ms * kTicksPerMs});
  props->put_EndTime(TimeSpan{safe_end_ms * kTicksPerMs});
  props->put_Position(TimeSpan{pos_ms * kTicksPerMs});
  props->put_MinSeekTime(TimeSpan{start_ms * kTicksPerMs});
  props->put_MaxSeekTime(TimeSpan{safe_end_ms * kTicksPerMs});

  return smtc2_->UpdateTimelineProperties(props.Get());
}
