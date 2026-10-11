import 'dart:ui';

/// S1 forces a 16:9 viewport (`RenderForce_16_by_9_AspectRatio(true)`,
/// 0x489720): within 0.01 of 16:9 the window is the viewport; else it is
/// pillarboxed (wider) or letterboxed (taller), centred
/// (research/2026-10-11/sp3f/REPORT-camera-fov.md §1.3).
Rect viewport169(Size size) {
  const a = 16 / 9;
  final r = size.width / size.height;
  if ((r - a).abs() <= 0.01) return Offset.zero & size;
  if (r > a) {
    final w = size.height * a;
    return Rect.fromLTWH((size.width - w) / 2, 0, w, size.height);
  }
  final h = size.width / a;
  return Rect.fromLTWH(0, (size.height - h) / 2, size.width, h);
}
