import 'package:mcsm_math/ucrt.dart' as ucrt;

double _f(double x) => ucrt.r32(x);

/// One filmic tonemap curve's keys as the scene stores them: black and
/// white point, pivot, shoulder and toe intensity, and whether "… Filmic
/// Sign" was negative (formats/s2/frame.md "Tonemap curves").
class S2TonemapKeys {
  const S2TonemapKeys(
    this.black,
    this.white,
    this.pivot,
    this.shoulder,
    this.toe, {
    this.negative = false,
  });

  final double black, white, pivot, shoulder, toe;
  final bool negative;
}

/// The curve's shader coefficients: the toe vector, the shoulder vector
/// (the fill uploads it less the toe one) and the pivot it switches at.
class S2TonemapCurve {
  const S2TonemapCurve(this.toe, this.shoulder, this.cutoff);
  final List<double> toe, shoulder;
  final double cutoff;
}

/// Solves one filmic curve as the exe's solver does, every step a float32
/// SSE operation in its order (formats/s2/frame.md "Tonemap curves"): the
/// pivot kept at least 0.001 above the black point and the white point
/// 0.001 above it, toe and shoulder strengths clamped to [0, 0.99], and one
/// of two piecewise rational forms picked by the sign.
S2TonemapCurve solveS2Tonemap(S2TonemapKeys k) {
  final eps = _f(0.001);
  final b = k.black >= 0 ? _f(k.black) : 0.0;
  var p = _f(k.pivot);
  if (_f(p - _f(b + eps)) < 0) p = _f(b + eps);
  var w = _f(k.white);
  if (_f(w - _f(p + eps)) < 0) w = _f(p + eps);
  final lim = _f(0.99);
  var t = _f(1 - _f(k.toe));
  if (t < 0) t = 0;
  if (_f(t - lim) >= 0) t = lim;
  var s = k.shoulder >= 0 ? _f(k.shoulder) : 0.0;
  s = _f(s - lim) >= 0 ? lim : s;
  final wp = _f(w - p);
  if (!k.negative) {
    final omt = _f(1 - t), oms = _f(1 - s);
    final a = _f(_f(p - b) * omt);
    final kk = _f(a / _f(_f(wp * oms) + a));
    final toe = [
      _f(omt * kk),
      _f(_f(kk * b) * _f(t - 1)),
      -t,
      _f(p - _f(omt * b)),
    ];
    final shoulder = [
      _f(_f(kk * s) + _f(1 - kk)),
      _f(_f(_f(_f(kk * w) * oms) + _f(_f(kk - 1) * p)) - _f(kk * p)),
      s,
      _f(_f(oms * w) - p),
    ];
    return S2TonemapCurve(toe, shoulder, p);
  }
  final omt = _f(1 - t), oms = _f(1 - s);
  final a = _f(_f(p - b) * oms);
  final kk = _f(a / _f(_f(wp * omt) + a));
  final omk = _f(1 - kk);
  final toe = [kk, -_f(kk * b), t, _f(_f(omt * p) - b)];
  final shoulder = [
    _f(_f(omk * oms) - _f(kk * s)),
    _f(_f(_f(kk * w) - _f(_f(kk * p) * oms)) - _f(_f(omk * p) * oms)),
    -s,
    _f(w - _f(oms * p)),
  ];
  return S2TonemapCurve(toe, shoulder, p);
}
