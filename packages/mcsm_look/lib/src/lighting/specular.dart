import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../materials/agent_look.dart';
import 'lighting.dart';

/// FactorA/FactorB/ToonThreshold for a triangle set's mSpecularPower [power]:
/// `sat(x·A + B)²` as the minimax fit of `x^(P/4)` on [0, 1], step for step
/// as the exe fits it (formats/telltale/visual/shading.md "Specular").
({double a, double b, double toon}) specularBand(double power, {double n = 2}) {
  // A pure function of the material's power: the exe fits it once, when it
  // builds the material; the look asks again whenever an object's constants
  // are rebuilt, so the fit is kept per power (two nested 100-step
  // bisections with pow are too slow to repeat per frame).
  if (n == 2 && power == power) {
    return _bands[power] ??= _specularBand(power, n);
  }
  return _specularBand(power, n);
}

final _bands = <double, ({double a, double b, double toon})>{};

({double a, double b, double toon}) _specularBand(double power, double n) {
  final p = power * 0.25;
  final toon = p > 0 ? libm.exp(libm.log(0.5) / p) : 0.0;
  if (n > p) return (a: 1.0, b: 0.0, toon: toon);
  final r = p / n;
  var lo = 0.0, hi = 1.0;
  var a = 1.0, b = 0.0;
  for (var i = 0; i < 100; i++) {
    final mid = (hi + lo) * 0.5;
    a = (_powf(mid, r) - 1.0) / (mid - 1.0);
    b = 1.0 - a;
    final e0 = _sideErr(p, n, a, b, 0.0, mid);
    final e1 = _sideErr(p, n, a, b, mid, 1.0);
    if (e1 > e0) {
      lo = mid;
    } else {
      hi = mid;
    }
    if ((e0 - e1).abs() <= 1e-4) break;
  }
  return (a: a, b: b, toon: toon);
}

double _powf(double a, double b) => a <= 0 && b > 0 ? 0.0 : libm.dpow(a, b);

double _sideErr(double p, double n, double a, double b, double lo, double hi) {
  final x0 = -b / a;
  var m = lo;
  for (var i = 0; i < 100; i++) {
    m = (lo + hi) * 0.5;
    final dg = x0 > m ? 0.0 : _powf(m * a + b, n - 1) * (n * a);
    final df = _powf(m, p - 1) * p;
    if (dg - df < 0) {
      lo = m;
    } else {
      hi = m;
    }
    if ((lo - hi).abs() <= 1e-4) break;
  }
  final g = x0 > m ? 0.0 : _powf(m * a + b, n);
  return (g - _powf(m, p)).abs();
}

/// A material's specular constants (formats/telltale/visual/shading.md
/// "Specular"): colour = agent "Render Specular Color" × mSpecularColor ×
/// the texture instance's Light Color Specular (no specular maps in the
/// treehouse), intensity = the instance's Light Intensity × (agent "Render
/// Specular Intensity" × the instance's Light Intensity Specular) ×
/// mfReflectivity; the shader takes `sat(colour·0.765625 − 0.015625)`.
class SpecParams {
  SpecParams(this.a, this.b, this.toon, this.rawColor, this.intensity);
  final double a, b, toon, intensity;

  /// sMaterialSpecularColor before the shader's remap.
  final Vector3 rawColor;

  /// `sat(colour·0.765625 − 0.015625)`.
  Vector3 get color => Vector3(
    (rawColor.x * 0.765625 - 0.015625).clamp(0.0, 1.0),
    (rawColor.y * 0.765625 - 0.015625).clamp(0.0, 1.0),
    (rawColor.z * 0.765625 - 0.015625).clamp(0.0, 1.0),
  );
}

SpecParams specularParams({
  required Vector4 materialColor,
  required double power,
  required double reflectivity,
  required AgentLook agent,
  TextureInstanceKeys instance = TextureInstanceKeys.none,
}) {
  final f = specularBand(power);
  final c = agent.specularColor;
  return SpecParams(
    f.a,
    f.b,
    f.toon,
    Vector3(
      c.x * materialColor.x * instance.specularR,
      c.y * materialColor.y * instance.specularG,
      c.z * materialColor.z * instance.specularB,
    ),
    instance.lightIntensity *
        (agent.specularIntensity * instance.lightIntensitySpecular) *
        reflectivity,
  );
}

/// VAR_SPECULAR_LIGHT (formats/telltale/visual/shading.md "Specular"): a
/// slot light with Light Intensity Specular > 1e-6, and the material not
/// masked by a zero intensity or a black specular colour.
bool specularOn(SpecParams s, ObjectLighting o) =>
    s.intensity > 1e-6 &&
    (s.rawColor.x > 0 || s.rawColor.y > 0 || s.rawColor.z > 0) &&
    o.slots.any((x) => x.light.specularIntensity > 1e-6);
