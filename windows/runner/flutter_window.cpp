#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <wtsapi32.h>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::CopySensitive(const std::string& text) {
  const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                        text.c_str(), -1, nullptr, 0);
  if (!count) return false;
  HGLOBAL data = GlobalAlloc(GMEM_MOVEABLE, count * sizeof(wchar_t));
  if (!data) return false;
  auto buffer = static_cast<wchar_t*>(GlobalLock(data));
  if (buffer) {
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1, buffer, count);
    GlobalUnlock(data);
    if (OpenClipboard(GetHandle())) {
      const bool written = EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, data);
      if (written) clipboard_sequence_ = GetClipboardSequenceNumber();
      CloseClipboard();
      if (written) return true;  // The system owns data after SetClipboardData.
    }
  }
  GlobalFree(data);
  return false;
}

void FlutterWindow::ClearSensitive() {
  if (!clipboard_sequence_ || !OpenClipboard(GetHandle())) return;
  if (GetClipboardSequenceNumber() == clipboard_sequence_) EmptyClipboard();
  clipboard_sequence_ = 0;
  CloseClipboard();
}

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
  using Value = flutter::EncodableValue;
  security_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "me.tbtparent.lockora/security",
      &flutter::StandardMethodCodec::GetInstance());
  security_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "copySensitive") {
      const auto text = std::get_if<std::string>(call.arguments());
      if (!text || !CopySensitive(*text)) {
        result->Error("clipboard", "无法复制");
        return;
      }
    } else if (call.method_name() == "clearSensitive") {
      ClearSensitive();
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
  WTSRegisterSessionNotification(GetHandle(), NOTIFY_FOR_THIS_SESSION);
  updater_ = std::make_unique<LockoraUpdater>(GetHandle(), flutter_controller_->engine()->messenger());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
  ClearSensitive();
  security_.reset();
  updater_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_WTSSESSION_CHANGE && wparam == WTS_SESSION_LOCK && security_) {
    ClearSensitive();
    security_->InvokeMethod("screenLocked", nullptr);
    return 0;
  }
  if (message == WM_DESTROY && security_) WTSUnRegisterSessionNotification(hwnd);
  if (updater_ && updater_->HandleMessage(message, wparam, lparam)) return 0;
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
