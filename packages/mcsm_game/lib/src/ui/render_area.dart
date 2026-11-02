// The render area GameApp.exe draws into (see
// formats/telltale/visual/post.md, "Render area"): the device (the window's back buffer) and, inside it, the screen
// the 3D scene and the UI scenes draw on.
import 'package:mcsm_lua/mcsm_lua.dart' show f32;

/// The screen inside a [width] × [height] device, as the exe sets it on
/// every device reset: with the force flag (`RenderForce_16_by_9_AspectRatio`)
/// and a device whose aspect is 0.01 or more off [aspect]
/// (`RenderSetAspectRatio`), the largest centred area of that aspect: a wider
/// device gets width trunc(height · aspect) (pillarbox), a narrower one
/// height trunc(width / aspect) (letterbox), in float32; otherwise the whole
/// device. S1's menus set the window's aspect, so they fill it; episodes set
/// 16:9 [ORACLE main menu and ep101 at three window sizes].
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
/// integers (formats "Render area").
({int x, int y}) exeScreenOffset(
  int width,
  int height,
  ({int width, int height}) screen,
) => (x: (width - screen.width) ~/ 2, y: (height - screen.height) ~/ 2);
