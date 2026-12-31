#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "display_bridge.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "mcsm/cursor" (warp): the game's pointer warps.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      cursor_channel_;

  // Lets Dart end the player at a logout or a shutdown. Returns after a few
  // seconds when Dart did not.
  void EndSession();

  // "mcsm/quit": the end of the session of Windows.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      quit_channel_;

  // "mcsm/display": the display's dynamic range for the build-time mods.
  std::unique_ptr<DisplayBridge> display_bridge_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
