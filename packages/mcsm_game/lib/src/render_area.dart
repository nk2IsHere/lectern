// The render area GameApp.exe draws into (docs/formats/visual.md "Render
// area"): the device (the window's back buffer) and, inside it, the screen
// the 3D scene and the UI scenes draw on.
import 'package:mcsm_lua/mcsm_lua.dart' show f32;

/// The screen inside a [width] × [height] device, as 0x489720 sets it on
/// every device reset ([0xdd3d58], [0xdd3d5c]): with the force flag
/// (`RenderForce_16_by_9_AspectRatio`, [0xdd3d8c]) and a device whose
/// aspect is 0.01 or more off [aspect] (`RenderSetAspectRatio`,
/// [0xdd90b8]), the largest centred area of that aspect: a wider device
/// gets width trunc(height · aspect) (pillarbox), a narrower one height
/// trunc(width / aspect) (letterbox), in float32; otherwise the whole
/// device.
///
/// S1's menus set the aspect to the window's ("Window Size" or "Fullscreen
/// Size", Menu_Main_Start), so they fill the window; episodes set 16:9
/// (EpisodeSystem.lua), so a 4:3 window shows them letterboxed and a 21:9
/// one pillarboxed [ORACLE 2026-10-27, VM 1: 1024×768 → menu 1024×768,
/// episode 1024×576; 1280×800 → 1280×800 / 1280×720; 2560×1080 →
/// 2560×1080 / 1920×1080].
({int width, int height}) exeScreen(
  int width,
  int height,
  double aspect,
  bool force,
) {
  if (width <= 0 || height <= 0) return (width: width, height: height);
  final a = f32(aspect);
  final ratio = f32(width.toDouble() / height.toDouble());
  if (!force || 0.01 > f32((ratio - a).abs())) {
    return (width: width, height: height);
  }
  if (ratio > a) {
    return (width: f32(height * a).truncate(), height: height);
  }
  return (width: width, height: f32(width / a).truncate());
}

/// The screen's offset in the device: centred, (device − screen) / 2 in
/// integers (0x489820).
({int x, int y}) exeScreenOffset(
  int width,
  int height,
  ({int width, int height}) screen,
) => (x: (width - screen.width) ~/ 2, y: (height - screen.height) ~/ 2);
