import 'dart:math' as math;

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

/// S1's glow chain on the CPU, as reference maths for the GPU pass
/// (research/2026-10-11/sp3g/REPORT-glow.txt §2). RGBM8 values are bytes
/// (r, g, b, a); UNORM stores round to nearest (INFERRED).

int _q8(double x) => (x.clamp(0.0, 1.0) * 255).round();

/// The shared RGBM8 encode E(v): a = ⌈255·sat(max(v, 1e-6))⌉/255, then
/// (v/a, a) stored as UNORM8.
List<int> rgbmEncode(Vector3 v) {
  final peak = math.max(math.max(v.x, v.y), math.max(v.z, 1e-6));
  final a = (255 * peak.clamp(0.0, 1.0)).ceilToDouble() / 255;
  return [_q8(v.x / a), _q8(v.y / a), _q8(v.z / a), _q8(a)];
}

/// D(t) = (rgb·a·4)², range 0..16.
Vector3 rgbmDecode(List<int> t) {
  final k = t[3] / 255 * 4;
  double c(int i) => libm.dpow(t[i] / 255 * k, 2);
  return Vector3(c(0), c(1), c(2));
}

/// CreateBufferRGBM (ps 5549): E(√C·0.25) of the display-space colour C.
List<int> createBufferRgbm(Vector3 c) => rgbmEncode(
  Vector3(
    math.sqrt(math.max(c.x, 0)),
    math.sqrt(math.max(c.y, 0)),
    math.sqrt(math.max(c.z, 0)),
  )..scale(0.25),
);

/// GlowPrepare (ps 4054) over a uniform region: c = D(rt2),
/// m = max(sat(lum − [threshold])·[intensity], G) with G the 8-bit mask,
/// then E(c·m·0.5). [threshold] and [intensity] are the scene's `FX Bloom
/// Threshold` / `FX Bloom Intensity`.
List<int> glowPrepare(
  List<int> rt2,
  double g, {
  double threshold = 1,
  double intensity = 0,
}) {
  final c = rgbmDecode(rt2);
  final lum = (c.x + c.y + c.z) / 3;
  final m = math.max(
    (lum - threshold).clamp(0.0, 1.0) * intensity,
    _q8(g) / 255,
  );
  return rgbmEncode(c..scale(m * 0.5));
}

/// Whether the glow chain runs (§3.1, §3.4, §3.6): the scene's `After
/// Effects Enabled` and something for GlowPrepare to pick out: a visible
/// material with glow > 0, or a `FX Bloom Intensity` above 0 (the exe runs
/// the chain every frame; the port skips it only when the mask is all 0 and
/// the bloom term is 0, where the chain adds nothing but its RGBM round
/// trip). Ep104's `cs_jesseKillsWitherStorm_1` keys the bloom to 0.5 over the
/// command-block flash in a scene without glow materials.
bool glowEnabled(
  bool afterEffectsEnabled,
  Iterable<double> glow, {
  double bloomIntensity = 0,
}) =>
    afterEffectsEnabled && (bloomIntensity > 0 || glow.any((g) => g > 0));
