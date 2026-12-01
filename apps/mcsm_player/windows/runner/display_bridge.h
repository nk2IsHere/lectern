#ifndef RUNNER_DISPLAY_BRIDGE_H_
#define RUNNER_DISPLAY_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

// The channel "mcsm/display" with the dynamic range of the window's display
// for the build-time mods and the switch of the view's swapchain.
//
// `range` answers `supported` (HDR on in the system for the window's
// display), `paperWhite` (the system's SDR content brightness in nits) and
// `peak` (the display's peak in nits). `setRange` with `hdr`, `paperWhite`
// and `peak` switches the view through the engine's
// FlutterDesktopViewSetPrismarineHdr and answers the swapchain's colour
// space, 0 SDR, 1 scRGB and 2 HDR10, or -1 while the view has no swapchain.
class DisplayBridge {
 public:
  explicit DisplayBridge(flutter::FlutterViewController* controller);

 private:
  flutter::EncodableMap Range() const;
  int Set(bool hdr, float paper_white, float peak);

  flutter::FlutterViewController* controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_DISPLAY_BRIDGE_H_
