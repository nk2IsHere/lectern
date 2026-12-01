#ifndef RUNNER_DISPLAY_BRIDGE_H_
#define RUNNER_DISPLAY_BRIDGE_H_

#include <flutter_linux/flutter_linux.h>

// Opens the channel "mcsm/display" with the dynamic range of [view]'s
// display for the build-time mods and the switch of the view's swapchain.
//
// `range` answers `supported` (a Wayland session on an engine with
// fl_view_set_prismarine_hdr), `paperWhite` and `peak` in nits (203 and
// 1000, since the session reports neither). `setRange` with `hdr`,
// `paperWhite` and `peak` calls the engine and answers 1 for HDR, 0 for SDR
// and -1 when the engine cannot show HDR, which its log line explains.
FlMethodChannel* display_bridge_new(FlView* view);

#endif  // RUNNER_DISPLAY_BRIDGE_H_
