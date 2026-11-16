import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

double _f(double x) => ucrt.r32(x);

/// One filmic tonemap curve's keys as the scene stores them: black and
/// white point, pivot, shoulder and toe intensity, and whether "… Filmic
/// Sign" was negative (formats/s2/frame.md "Tonemap curves").
class TonemapKeys {
  const TonemapKeys(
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
class TonemapCurve {
  const TonemapCurve(this.toe, this.shoulder, this.cutoff);
  final List<double> toe, shoulder;
  final double cutoff;
}

/// Solves one filmic curve as the exe's solver does, every step a float32
/// SSE operation in its order (formats/s2/frame.md "Tonemap curves"): the
/// pivot kept at least 0.001 above the black point and the white point
/// 0.001 above it, toe and shoulder strengths clamped to [0, 0.99], and one
/// of two piecewise rational forms picked by the sign.
TonemapCurve solveTonemap(TonemapKeys k) {
  final out = Float64List(9);
  solveTonemapInto(
    k.black,
    k.white,
    k.pivot,
    k.shoulder,
    k.toe,
    k.negative,
    out,
  );
  return TonemapCurve(
    List.of(Float64List.sublistView(out, 0, 4)),
    List.of(Float64List.sublistView(out, 4, 8)),
    out[8],
  );
}

/// [solveTonemap] of the keys given one by one, into [out]: the toe vector
/// at 0–3, the shoulder vector at 4–7, the cutoff at 8 (perf: two lists and
/// a curve per solve, eight solves a frame).
void solveTonemapInto(
  double black,
  double white,
  double pivot,
  double shoulder,
  double toe,
  bool negative,
  Float64List out,
) {
  final eps = _f(0.001);
  final b = black >= 0 ? _f(black) : 0.0;
  var p = _f(pivot);
  if (_f(p - _f(b + eps)) < 0) p = _f(b + eps);
  var w = _f(white);
  if (_f(w - _f(p + eps)) < 0) w = _f(p + eps);
  final lim = _f(0.99);
  var t = _f(1 - _f(toe));
  if (t < 0) t = 0;
  if (_f(t - lim) >= 0) t = lim;
  var s = shoulder >= 0 ? _f(shoulder) : 0.0;
  s = _f(s - lim) >= 0 ? lim : s;
  final wp = _f(w - p);
  out[8] = p;
  if (!negative) {
    final omt = _f(1 - t), oms = _f(1 - s);
    final a = _f(_f(p - b) * omt);
    final kk = _f(a / _f(_f(wp * oms) + a));
    out
      ..[0] = _f(omt * kk)
      ..[1] = _f(_f(kk * b) * _f(t - 1))
      ..[2] = -t
      ..[3] = _f(p - _f(omt * b))
      ..[4] = _f(_f(kk * s) + _f(1 - kk))
      ..[5] = _f(_f(_f(_f(kk * w) * oms) + _f(_f(kk - 1) * p)) - _f(kk * p))
      ..[6] = s
      ..[7] = _f(_f(oms * w) - p);
    return;
  }
  final omt = _f(1 - t), oms = _f(1 - s);
  final a = _f(_f(p - b) * oms);
  final kk = _f(a / _f(_f(wp * omt) + a));
  final omk = _f(1 - kk);
  out
    ..[0] = kk
    ..[1] = -_f(kk * b)
    ..[2] = t
    ..[3] = _f(_f(omt * p) - b)
    ..[4] = _f(_f(omk * oms) - _f(kk * s))
    ..[5] = _f(_f(_f(kk * w) - _f(_f(kk * p) * oms)) - _f(_f(omk * p) * oms))
    ..[6] = -s
    ..[7] = _f(w - _f(oms * p));
}
