import 'dart:ui';

/// `ui_overlay` (ui_overlay.scene, render priority 150): a full-screen quad of
/// `Text Background Color` while `Runtime: Visible`
/// (research/2026-10-11/sp3f/REPORT-opening.md §7.4); drawn over the scene in
/// display space, as the exe blends in gamma space. Null when nothing shows.
Color? overlayColor(Object? Function(String key) props) {
  if (props('Runtime: Visible') != true) return null;
  final c = props('Text Background Color');
  if (c is! List || c.length < 4) return null;
  double ch(int i) => (c[i] as num).toDouble().clamp(0.0, 1.0);
  return Color.from(alpha: ch(3), red: ch(0), green: ch(1), blue: ch(2));
}
