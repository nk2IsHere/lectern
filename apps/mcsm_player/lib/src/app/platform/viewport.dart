import 'dart:ui';

import 'package:mcsm_game/mcsm_game.dart' show exeScreen, exeScreenOffset;

/// The screen the game draws on inside a window of [size] logical pixels at
/// [pixelRatio] (`exeScreen`; see formats/telltale/visual/post.md, "Render
/// area"): the window in device pixels is the
/// device; with the force flag a device 0.01 or more off [aspect] gets the
/// largest centred area of that aspect, with black bars around it. S1's
/// menus set the window's own aspect and fill it; its episodes set 16:9
/// (pillarbox in a wider window, letterbox in a taller one).
Rect screenRect(
  Size size,
  double pixelRatio, {
  required double aspect,
  required bool force,
}) {
  final w = (size.width * pixelRatio).round();
  final h = (size.height * pixelRatio).round();
  if (w <= 0 || h <= 0) return Offset.zero & size;
  final s = exeScreen(w, h, aspect, force);
  final o = exeScreenOffset(w, h, s);
  return Rect.fromLTWH(
    o.x / pixelRatio,
    o.y / pixelRatio,
    s.width / pixelRatio,
    s.height / pixelRatio,
  );
}

/// The window's size in device pixels (the game's device).
(int, int) devicePixels(Size size, double pixelRatio) =>
    ((size.width * pixelRatio).round(), (size.height * pixelRatio).round());
