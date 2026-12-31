#include "flutter_window.h"

#include <optional>

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include "flutter/generated_plugin_registrant.h"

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // "mcsm/cursor" warp(x, y): the game's cursor warps (the exe's
  // SetCursorPos; the reticle re-centres every frame) move the OS pointer.
  // (x, y) are Flutter logical coordinates, top-left origin of the view.
  cursor_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "mcsm/cursor",
          &flutter::StandardMethodCodec::GetInstance());
  cursor_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args =
            std::get_if<flutter::EncodableList>(call.arguments());
        // An unattended or capture run never moves the user's pointer,
        // whatever the game thinks of its focus (a replayed route carries
        // the recorded focus).
        if (IsBackground()) {
          result->Success();
          return;
        }
        if (call.method_name() == "warp" && args != nullptr &&
            args->size() == 2 && flutter_controller_) {
          const auto* x = std::get_if<double>(&(*args)[0]);
          const auto* y = std::get_if<double>(&(*args)[1]);
          HWND view = flutter_controller_->view()->GetNativeWindow();
          if (x != nullptr && y != nullptr && view != nullptr) {
            const double scale = FlutterDesktopGetDpiForHWND(view) / 96.0;
            POINT p{static_cast<LONG>(*x * scale),
                    static_cast<LONG>(*y * scale)};
            ClientToScreen(view, &p);
            SetCursorPos(p.x, p.y);
          }
        }
        result->Success();
      });

  quit_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "mcsm/quit",
          &flutter::StandardMethodCodec::GetInstance());

  display_bridge_ = std::make_unique<DisplayBridge>(flutter_controller_.get());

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
  cursor_channel_ = nullptr;
  quit_channel_ = nullptr;
  display_bridge_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::EndSession() {
  if (!quit_channel_) return;
  // Windows ends a program that takes longer than about 5 s.
  constexpr ULONGLONG kMostMilliseconds = 4000;
  quit_channel_->InvokeMethod("closed",
                              std::make_unique<flutter::EncodableValue>());
  // Dart runs in this thread's messages and ends the process there.
  const ULONGLONG end = ::GetTickCount64() + kMostMilliseconds;
  for (ULONGLONG now = ::GetTickCount64(); now < end;
       now = ::GetTickCount64()) {
    ::MsgWaitForMultipleObjectsEx(0, nullptr, static_cast<DWORD>(end - now),
                                  QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    ::MSG msg;
    while (::PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      ::TranslateMessage(&msg);
      ::DispatchMessageW(&msg);
    }
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_ENDSESSION:
      // Windows ends the process after this message.
      if (wparam) EndSession();
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
