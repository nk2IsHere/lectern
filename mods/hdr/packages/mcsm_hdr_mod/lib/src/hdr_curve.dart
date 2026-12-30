// The maths of the output pass (shaders/frame/Frame/output.frag): the
// highlight curve and the black level.
import 'dart:math' as math;

export 'package:mcsm_look/mcsm_look.dart'
    show
        halfBits,
        halfExr,
        halfValue,
        rangeAbove,
        readExtended,
        srgbDecode,
        srgbEncode;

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

/// Returns the encoded value [e] with the black level [black], from -1 to 1,
/// as the output pass applies it: an exponent of 1 - black / 2 at black that
/// fades to 1 toward white. 0 returns [e] as it is.
double blackLevel(double e, double black) {
  if (black == 0 || e <= 0) return e;
  final c = 1 - math.min(e, 1.0);
  final near = c * c * c * c;
  return math.pow(e, 1 - 0.5 * black * near).toDouble();
}
