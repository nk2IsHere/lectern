import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// S1's toon outline (SceneToonOutline2, effect 11) as reference maths
/// (research/2026-10-11/sp3g/REPORT-outline.txt §2.3–2.5; outline_ref.py).
/// COLOR1.x is 1 for every mesh without slot 6 (the engine's default stream,
/// §3), so it is folded in.

/// A triangle set's outline constants (D3DMesh::TriangleSet +0xb0..+0xdc).
class OutlineMaterial {
  const OutlineMaterial({
    required this.color,
    required this.invertColor,
    required this.size,
    required this.minZ,
    required this.maxZ,
  });

  /// mToonOutlineColor, mToonOutlineInvertColor.
  final Vector4 color, invertColor;

  /// mToonOutlineSize, mToonMinZConstOutlineSize, mToonMaxZConstOutlineSize.
  final double size, minZ, maxZ;
}

/// BufferOutline (0x6a2a6f): the silhouette colour, its invert colour and
/// (MinZ, MaxZ, size·0.5).
class OutlineBuffer {
  const OutlineBuffer(this.silColor, this.invertColor, this.params);
  final Vector4 silColor, invertColor;
  final Vector3 params;
}

/// BufferOutline for [m]: the agent's `Toon Outline Color` when its
/// `Override Toon Outline Color` is on, else the material's (§2.3).
OutlineBuffer outlineBuffer(
  OutlineMaterial m, {
  bool override = false,
  Vector4? color,
}) => OutlineBuffer(
  (override && color != null ? color : m.color).clone(),
  m.invertColor.clone(),
  Vector3(m.minZ, m.maxZ, m.size * 0.5),
);

/// Whether a set's hull is drawn (§2.2): `Render Color Write`, `Render Toon
/// Outline` and material bit 21 (S1's outlined sets all have bit 20 too).
bool outlineDrawn(
  int flags, {
  required bool colorWrite,
  required bool toonOutline,
}) => colorWrite && toonOutline && flags & 0x200000 != 0;

/// The VS's shader literal (§2.4, meaning unknown; used verbatim).
const outlineScale = 0.606693;

/// The band's screen width in px for a viewport [height] px tall at view
/// depth [depth]: size·0.5·0.05·(H/2)/(0.606693·clamp(d, MinZ, MaxZ)).
double outlineBandPx(OutlineMaterial m, double depth, double height) =>
    m.size *
    0.5 *
    0.05 *
    (height / 2) /
    (outlineScale * depth.clamp(m.minZ, m.maxZ));

/// VS 4002's clip-space push for a vertex at view-space [p] (right-handed,
/// view depth d = −z) with view-space toon normal [n], under a D3D RH
/// perspective (P00, P11, near, far): the NDC offset along the projected
/// normal, (k/(0.606693·aspect·dc), k/(0.606693·dc)) with k = size·0.5·0.05
/// and dc = clamp(d, MinZ, MaxZ), and the NDC depth push
/// min(1 − ndcZ, |P22·n.z|·0.001). [params] is BufferOutline's.
(Vector2, double) outlineNdcOffset(
  Vector3 params,
  Vector3 p,
  Vector3 n, {
  required double p00,
  required double p11,
  required double zn,
  required double zf,
}) {
  final d = -p.z;
  final dc = d.clamp(params.x, params.y);
  final aspect = p11 / p00;
  final k = params.z * 0.05;
  final ox = k / math.max(outlineScale * aspect * dc, 0.01);
  final oy = k / math.max(outlineScale * dc, 0.01);
  final u = n.normalized();
  final p22 = zf / (zn - zf);
  final cx = u.x * p00, cy = u.y * p11, cz = u.z * p22;
  final l = math.sqrt(cx * cx + cy * cy);
  final dir = l > 0 ? Vector2(cx / l, cy / l) : Vector2.zero();
  // clip.z = z·P22 + zn·zf/(zn − zf), w = d; NDC z = clip.z / w.
  final ndcZ = (p.z * p22 + zn * zf / (zn - zf)) / d;
  return (
    Vector2(dir.x * ox, dir.y * oy),
    math.min(1 - ndcZ, cz.abs() * 0.001),
  );
}

/// PS 4000/4001/4003/4004/4005 (§2.5): the silhouette colour, VAR_SHADOW's
/// lerp toward the invert colour by occ = 1 − [shadow]·[shadowIntensity],
/// colour correction by [plane], fog toward [fogColor] by [fogAmount], then
/// × exposure, max 0; alpha 1.
Vector4 outlinePixel(
  OutlineBuffer b, {
  required double exposure,
  Vector3? fogColor,
  double fogAmount = 0,
  double? shadow,
  double shadowIntensity = 1,
  Vector4? plane,
}) {
  var c = b.silColor.xyz;
  if (shadow != null) {
    final occ = 1 - shadow * shadowIntensity;
    final iv = b.invertColor.xyz;
    c = iv + (c - iv) * occ;
  }
  if (plane != null) {
    final lum = 0.3 * c.x + 0.59 * c.y + 0.11 * c.z;
    c = c + (plane.xyz * lum - c) * plane.w;
  }
  if (fogColor != null) c = c + (fogColor - c) * fogAmount;
  c = c * exposure;
  return Vector4(math.max(c.x, 0), math.max(c.y, 0), math.max(c.z, 0), 1);
}
