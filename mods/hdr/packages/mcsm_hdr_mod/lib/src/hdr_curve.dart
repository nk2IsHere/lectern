// The maths of the output pass (shaders/frame/Frame/output.frag): the
// highlight curve and the extended sRGB curve.
import 'dart:math' as math;
import 'dart:typed_data';

/// Returns the highlight curve h at [x], a linear value relative to paper
/// white, for a display whose [peak] over paper white is P. The curve is the
/// identity up to 1. Above it the slope starts at 1 and the curve approaches
/// P. A peak of 1 or less clips at 1 as the SDR picture does.
double highlight(double x, double peak) {
  if (x <= 1) return x;
  if (peak <= 1) return 1;
  final room = peak - 1;
  return 1 + room * (1 - math.exp(-(x - 1) / room));
}

/// Returns the sRGB encoding of the linear value [x], mirrored below 0 and
/// continued above 1.
double srgbEncode(double x) {
  final a = x.abs();
  final e = a <= 0.0031308
      ? a * 12.92
      : 1.055 * math.pow(a, 1 / 2.4).toDouble() - 0.055;
  return x < 0 ? -e : e;
}

/// Returns the linear value of the sRGB encoded value [x], mirrored below 0
/// and continued above 1.
double srgbDecode(double x) {
  final a = x.abs();
  final d = a <= 0.04045 ? a / 12.92 : math.pow((a + 0.055) / 1.055, 2.4);
  return (x < 0 ? -d : d).toDouble();
}

/// Returns the encoded value [e] with the black level [black], from -1 to 1,
/// as the output pass applies it: an exponent of 1 - black / 2 at black that
/// fades to 1 toward white. 0 returns [e] as it is.
double blackLevel(double e, double black) {
  if (black == 0 || e <= 0) return e;
  final c = 1 - math.min(e, 1.0);
  final near = c * c * c * c;
  return math.pow(e, 1 - 0.5 * black * near).toDouble();
}

/// Returns the share of the pixels of [rgba] with a colour channel above
/// paper white and the largest channel value.
({double share, double largest}) rangeAbove(Float32List rgba) {
  var above = 0;
  var largest = 0.0;
  final n = rgba.length ~/ 4;
  for (var p = 0; p < n; p++) {
    final r = rgba[p * 4], g = rgba[p * 4 + 1], b = rgba[p * 4 + 2];
    final m = math.max(r, math.max(g, b));
    if (m > 1) above++;
    if (m > largest) largest = m;
  }
  return (share: n == 0 ? 0 : above / n, largest: largest);
}
