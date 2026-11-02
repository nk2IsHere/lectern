import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../frame/frames.dart';
import '../lighting/light.dart';

// S1's projector lights (docs/formats/visual.md, "Projector lights"). The
// shadow-light dispatch 0x682e90 builds one deferred pass per light that is on:
// type 5 "Gobo Shadows" (0x682100, effect 49 ProjectedTextureShadow) into the
// occlusion buffer RT10 with the shadow apply passes, type 6 "Gobo Color"
// (0x682760, effect 50 ProjectedTextureColor) into the colour buffer after
// Main_Alpha. Both project `Light Spot Texture` from the light through a
// perspective whose fovY is `Light Spot Outer Radius` degrees, and both build
// nothing when that texture doesn't load (0x6827f1, 0x682194): every Ep101
// Gobo Color light names a texture that is not in the install.

/// Whether GameApp.exe builds a projector pass for [l] this frame: a type 5
/// or 6 light that is on (0x682f50) whose spot texture loads.
bool goboDrawn(TtLight l) =>
    (l.type == 5 || l.type == 6) && l.on && l.spotTexture != null;

/// The rows mapping a flutter_scene world point (x, y, z, 1) to the light's
/// clip x, y and w (0x6800e0 for the view, 0x672740 for the projection):
/// view = the light's inverse rotation and position (Telltale frame), then
/// PerspectiveFovRH(fovY = Outer Radius·π/180, aspect 1, near 1, far 300).
/// The light looks along its +Z, so clip w = −z is negative in front of it;
/// the shaders test |x|, |y| ≤ −w and divide by w (texldp).
List<Vector4> goboClipRows(TtLight l) {
  // f32 as the exe: Outer Radius × 0.017453292 (0xc33c6c), × 0.5 (0xc2c67c).
  final half = _f32(_f32(l.spotOuterRadius * _f32(math.pi / 180)) * 0.5);
  final ys = 1 / libm.tan(half);
  final inv = Quaternion(
    -l.rotation.x,
    -l.rotation.y,
    -l.rotation.z,
    l.rotation.w,
  );
  // A = the inverse rotation as columns; p_l = A·(F·p_fs − position) with
  // F = diag(1, 1, −1).
  final c0 = exeRotate(inv, Vector3(1, 0, 0));
  final c1 = exeRotate(inv, Vector3(0, 1, 0));
  final c2 = exeRotate(inv, Vector3(0, 0, 1));
  final t = exeRotate(inv, -l.position);
  Vector4 row(int i, double s) {
    double at(Vector3 c) => i == 0
        ? c.x
        : i == 1
        ? c.y
        : c.z;
    return Vector4(at(c0) * s, at(c1) * s, -at(c2) * s, at(t) * s);
  }

  return [row(0, ys), row(1, ys), row(2, -1)];
}

/// The projector's 3×2 texture matrix as the exe uploads it
/// (sShadowTextureMatrix0/1 = m00, m01, m10, m11, m30, m31; 0x67c620 from
/// 0x6839fb): in row-vector order scale (about the origin 0, 0), shear about
/// Shear Origin, rotate about Rotate Origin, translate, then the NDC → UV
/// map u = x/2 + 1/2, v = y/2 + 1/2 (no flip). uv = (x/w, y/w, 1)·M.
Float32List goboTextureMatrix(GoboTextureKeys k) {
  // Row-vector 3×3 affine matrices [a b 0; c d 0; e f 1] as (a, b, c, d, e, f).
  List<double> mul(List<double> p, List<double> q) => [
    p[0] * q[0] + p[1] * q[2],
    p[0] * q[1] + p[1] * q[3],
    p[2] * q[0] + p[3] * q[2],
    p[2] * q[1] + p[3] * q[3],
    p[4] * q[0] + p[5] * q[2] + q[4],
    p[4] * q[1] + p[5] * q[3] + q[5],
  ];
  List<double> move(double x, double y) => [1, 0, 0, 1, x, y];
  final scale = [k.scale.x, 0.0, 0.0, k.scale.y, 0.0, 0.0];
  // m10 = shear x, m01 = shear y, m30/m31 = −(origin·shear) (0x67c84b).
  final shear = [
    1.0,
    k.shear.y,
    k.shear.x,
    1.0,
    -(k.shearOrigin.y * k.shear.x),
    -(k.shearOrigin.x * k.shear.y),
  ];
  // The quaternion about +Z (0xd893a4) for Rotate degrees, as a row-vector
  // matrix (INFERRED: D3DX's sense; every Ep101 light keeps Rotate 0).
  final a = k.rotate * math.pi / 180;
  final rot = [libm.cos(a), libm.sin(a), -libm.sin(a), libm.cos(a), 0.0, 0.0];
  final ro = k.rotateOrigin;
  var m = mul(scale, shear);
  m = mul(mul(mul(m, move(-ro.x, -ro.y)), rot), move(ro.x, ro.y));
  m[4] += k.translate.x;
  m[5] += k.translate.y;
  final f = mul(m, [0.5, 0, 0, 0.5, 0.5, 0.5]);
  return Float32List.fromList(f);
}

double _f32(double x) => (Float32List(1)..[0] = x)[0];

/// Gobo Color's blend from `Light Spot Alpha Mode` through 0x4f67a0 (no
/// alpha test): 5, 8, 11, 12 SRCALPHA/ONE; 6, 13, 14 DESTCOLOR/ZERO; 7
/// ZERO/INVSRCCOLOR; 1 SRCALPHA/INVSRCALPHA; any other mode draws unblended
/// (INFERRED from the table's other entries; no S1 light uses one).
enum GoboBlend { none, alpha, add, multiply, invSrcColor }

GoboBlend goboColorBlend(int mode) => switch (mode) {
  1 => GoboBlend.alpha,
  5 || 8 || 11 || 12 => GoboBlend.add,
  6 || 13 || 14 => GoboBlend.multiply,
  7 => GoboBlend.invSrcColor,
  _ => GoboBlend.none,
};

/// sShadowGutterColor for a Gobo Color pass: 1 for the multiply modes (6,
/// 13, 14), else 0 (0x682d8d): outside the frustum the pass leaves the
/// colour as it is under those blends and adds nothing under the others.
double goboColorGutter(int mode) =>
    mode == 6 || mode == 13 || mode == 14 ? 1 : 0;

/// sShadowLightColor for a Gobo Color pass: rgb = (dark + (colour −
/// dark)·dimmer)·intensity (no ×0.5 for types 5/6, 0x6839e6), a = `Light
/// Spot Alpha`.
Vector4 goboColor(TtLight l) {
  final f = l.finalColor;
  return Vector4(f.x, f.y, f.z, l.spotAlpha);
}

/// The pass's `GoboColorInfo` block (shaders/tt_gobo_color.frag): the clip
/// rows, the texture matrix, the colour, then (gutter, blend).
Float32List goboColorUniforms(TtLight l) {
  final rows = goboClipRows(l);
  final t = goboTextureMatrix(l.spotTextureKeys);
  final c = goboColor(l);
  return Float32List.fromList([
    for (final r in rows) ...[r.x, r.y, r.z, r.w],
    t[0], t[1], t[2], t[3], //
    t[4], t[5], 0, 0,
    c.x, c.y, c.z, c.w,
    goboColorGutter(l.spotAlphaMode),
    goboColorBlend(l.spotAlphaMode).index.toDouble(), 0, 0,
  ]);
}

/// One display pixel [dst] after a Gobo Color pass whose output there is
/// [src] (gobo × colour inside, the gutter outside), saturated as the RGBA8
/// target stores it.
Vector3 goboColorComposite(Vector3 dst, Vector4 src, GoboBlend blend) {
  double sat(double v) => v.clamp(0.0, 1.0);
  final s = Vector4(sat(src.x), sat(src.y), sat(src.z), sat(src.w));
  Vector3 c(double Function(double d, double s) f) =>
      Vector3(sat(f(dst.x, s.x)), sat(f(dst.y, s.y)), sat(f(dst.z, s.z)));
  return switch (blend) {
    GoboBlend.alpha => c((d, x) => x * s.w + d * (1 - s.w)),
    GoboBlend.add => c((d, x) => x * s.w + d),
    GoboBlend.multiply => c((d, x) => d * x),
    GoboBlend.invSrcColor => c((d, x) => d * (1 - x)),
    GoboBlend.none => c((d, x) => x),
  };
}
