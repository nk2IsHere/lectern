import 'dart:math' as math;

/// The sRGB encoding of the linear value [x], mirrored below 0 and continued
/// above 1, for white.
double srgbEncode(double x) {
  final a = x.abs();
  final e = a <= 0.0031308
      ? a * 12.92
      : 1.055 * math.pow(a, 1 / 2.4).toDouble() - 0.055;
  return x < 0 ? -e : e;
}

/// The encoded value [e] with the black level [black], from -1 to 1, as
/// shaders/hdr/output.frag applies it. The exponent is 1 - black / 2 at black
/// and fades to 1 toward white. 0 returns [e] as it is.
double blackLevel(double e, double black) {
  if (black == 0 || e <= 0) return e;
  final c = 1 - math.min(e, 1.0);
  final near = c * c * c * c;
  return math.pow(e, 1 - 0.5 * black * near).toDouble();
}
