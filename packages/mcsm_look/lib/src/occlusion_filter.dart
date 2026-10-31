import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

// S1's screen-space shadow occlusion buffer and its filter, the CPU
// reference of what TtShadows draws on the GPU (shaders/
// tt_shadow_occlusion.frag, tt_shadow_filter.frag):
//
// - the apply passes (effect 48, ps 5610) write RT10 "Occlusion" (RGBA8, full
//   size [EXE 0x9836dc..0x983708]): rg = the pixel's linear depth (view
//   depth / far) packed as x + y/255, b = the view-space normal's x, a = the
//   occlusion (alpha MAX over casters);
// - post pass 22 runs FX_OcclusionFilter (effect 33, programs 41236/41237)
//   in place on RT10 right after the apply passes [EXE 0x4857d8..0x485809];
//   its two passes (ps 5556 horizontal, 5557 vertical; the second reads the
//   first's output) are a depth- and normal-aware blur of the occlusion;
// - receivers read RT10.a at their own pixel (program 22, ps 19).

/// A D3D9 UNORM8 store: saturated, rounded to the nearest 1/255.
double q8(double x) => (x.clamp(0.0, 1.0) * 255 + 0.5).floorToDouble() / 255;

double _frac(double x) => x - x.floorToDouble();

/// The depth a tap reads back from the apply pass's packing (ps 5610:
/// `frc(d·(1, 255))`, x −= y/255, both stored as UNORM8; the filter reads
/// x + y/255).
double packedDepth(double d) {
  final hi = _frac(d), lo = _frac(255 * d);
  return q8(hi - lo / 255) + q8(lo) / 255;
}

/// One RT10 texel: [depth] = the linear depth map's value at the pixel
/// (sLinearDepthMap, the filter's centre depth, unpacked), [packed] =
/// [packedDepth], [normalX] = the stored normal x (UNORM8, so negatives read
/// 0), [occlusion] = RT10.a.
class OcclusionTexel {
  const OcclusionTexel(this.depth, this.packed, this.normalX, this.occlusion);
  final double depth, packed, normalX, occlusion;

  /// The clear value ("Clear occlusion"): nothing written.
  static const empty = OcclusionTexel(0, 0, 0, 0);
}

/// A tap's weight: `max(1 − 2|Δn| − 8000|Δd|, 0)` (ps 5556 c11 = (1/255, 2,
/// 1, 8000)), Δd between the centre's linear depth and the tap's packed one.
double occlusionFilterWeight(
  double centreDepth,
  double tapPacked,
  double centreNormalX,
  double tapNormalX,
) => math.max(
  1 -
      2 * (centreNormalX - tapNormalX).abs() -
      8000 * (centreDepth - tapPacked).abs(),
  0.0,
);

/// The filter's scale along one axis: [size] pixels, the projection's P00
/// (or P11) and the camera's far plane. sCameraFilterSize = 1/(800 ·
/// sCameraParams · far) with sCameraParams = 2·tan(fov/2) = 2/P00
/// (BufferCamera floats 38/39, 0x67c11f..0x67c142); in pixels that is
/// size·P00/(1600·far) per unit of linear depth.
double occlusionFilterScale(double size, double p, double far) =>
    size * p / (1600 * far);

/// The tap step in pixels at a pixel of linear depth [depth] (view depth /
/// far): `min(sBackbufferParams, sCameraFilterSize / depth)`, i.e. one
/// pixel, or 1/800 of a world unit where that is smaller.
double occlusionFilterStepPixels(double scale, double depth) =>
    depth <= 0 ? 1 : math.min(1, scale / depth);

/// The tap offsets in steps (ps 5556: −6, −3, +3, +6).
const occlusionFilterTaps = [-6.0, -3.0, 3.0, 6.0];

/// A bilinear (LINEAR, CLAMP) read of [row] at pixel position [x] (texel
/// centres at whole numbers).
OcclusionTexel _sample(List<OcclusionTexel> row, double x) {
  final b = x.floorToDouble();
  final f = x - b;
  OcclusionTexel at(int i) => row[i.clamp(0, row.length - 1)];
  final a = at(b.toInt()), c = at(b.toInt() + 1);
  double l(double u, double v) => u + (v - u) * f;
  return OcclusionTexel(
    l(a.depth, c.depth),
    l(a.packed, c.packed),
    l(a.normalX, c.normalX),
    l(a.occlusion, c.occlusion),
  );
}

/// One filter pass along [row] with a fixed tap step: each texel keeps its
/// rgb and gets `(occ + Σ wᵢ·occᵢ)/(1 + Σ wᵢ)`, stored as UNORM8.
List<OcclusionTexel> occlusionFilterRow(
  List<OcclusionTexel> row, {
  required double stepPixels,
}) => [
  for (var i = 0; i < row.length; i++)
    () {
      final c = row[i];
      var sum = c.occlusion, weights = 0.0;
      for (final k in occlusionFilterTaps) {
        final t = _sample(row, i + k * stepPixels);
        final w = occlusionFilterWeight(
          c.depth,
          t.packed,
          c.normalX,
          t.normalX,
        );
        sum += w * t.occlusion;
        weights += w;
      }
      return OcclusionTexel(
        c.depth,
        c.packed,
        c.normalX,
        q8(sum / (1 + weights)),
      );
    }(),
];

/// Both passes over [image] (rows of texels): horizontal, then vertical over
/// the horizontal pass's output.
List<List<OcclusionTexel>> occlusionFilterImage(
  List<List<OcclusionTexel>> image, {
  required double stepX,
  required double stepY,
}) {
  final h = [for (final r in image) occlusionFilterRow(r, stepPixels: stepX)];
  final height = h.length, width = height == 0 ? 0 : h.first.length;
  final cols = [
    for (var x = 0; x < width; x++)
      occlusionFilterRow([
        for (var y = 0; y < height; y++) h[y][x],
      ], stepPixels: stepY),
  ];
  return [
    for (var y = 0; y < height; y++)
      [for (var x = 0; x < width; x++) cols[x][y]],
  ];
}

/// The render camera as the occlusion pass needs it, recovered from its
/// view-projection (a perspective projection with no lens shift, any depth
/// range): the eye, the screen-right axis, the planar view depth, P00, P11
/// and the far plane.
class ScreenCamera {
  ScreenCamera._(
    this.viewProjection,
    this.eye,
    this.right,
    this.p00,
    this.p11,
    this.far,
    this._depthRow, {
    this.near = double.nan,
    double fwdLen = 1,
  }) : _fwdLen = fwdLen;

  factory ScreenCamera.fromViewProjection(Matrix4 vp) {
    Vector3 xyz(Vector4 r) => Vector3(r.x, r.y, r.z);
    final r0 = vp.getRow(0), r1 = vp.getRow(1), r2 = vp.getRow(2);
    final r3 = vp.getRow(3);
    // The eye: clip x = y = w = 0.
    final m = Matrix3.columns(xyz(r0), xyz(r1), xyz(r3))..transpose();
    final eye = Matrix3.copy(m)..invert();
    final e = eye.transformed(Vector3(-r0.w, -r1.w, -r3.w));
    final fwdLen = xyz(r3).length;
    final depthRow = r3 / fwdLen;
    // Along the view axis z_clip = α·w + β; the far plane is z_ndc = 1.
    final alpha = xyz(r2).dot(xyz(r3)) / (fwdLen * fwdLen);
    final beta = r2.w - alpha * r3.w;
    final far = beta / (1 - alpha) / fwdLen;
    // The near plane is z_ndc = 0 (the 3D hosts' depth runs 0..1, not
    // reversed).
    final near = -beta / alpha / fwdLen;
    final p00 = xyz(r0).length / fwdLen, p11 = xyz(r1).length / fwdLen;
    return ScreenCamera._(
      vp,
      e,
      xyz(r0)..normalize(),
      p00,
      p11,
      far,
      depthRow,
      near: near,
      fwdLen: fwdLen,
    );
  }

  /// The near plane's view depth.
  final double near;
  final double _fwdLen;

  /// The 8 world corners (flutter_scene frame) of the view frustum between
  /// the planar view depths [a] and [b] (0x5f95f0: the camera's projection
  /// with its near and far planes at [a] and [b], unprojected at NDC x, y =
  /// ±1, z = 0 and 1).
  List<Vector3> sliceCorners(double a, double b) {
    final r0 = viewProjection.getRow(0), r1 = viewProjection.getRow(1);
    final r3 = viewProjection.getRow(3);
    final out = <Vector3>[];
    for (final d in [a, b]) {
      final w = _fwdLen * d;
      for (final (x, y) in const [
        (-1.0, -1.0),
        (1.0, -1.0),
        (-1.0, 1.0),
        (1.0, 1.0),
      ]) {
        // r0·p' = x·w, r1·p' = y·w, r3·p' = w (p' = (p, 1)).
        final m = Matrix3(
          r0.x,
          r1.x,
          r3.x, //
          r0.y,
          r1.y,
          r3.y,
          r0.z,
          r1.z,
          r3.z,
        )..invert();
        out.add(m.transformed(Vector3(x * w - r0.w, y * w - r1.w, w - r3.w)));
      }
    }
    return out;
  }

  final Matrix4 viewProjection;
  final Vector3 eye, right;
  final double p00, p11, far;
  final Vector4 _depthRow;

  /// The planar view depth row: depth = row · (p, 1).
  Vector4 get depthRow => _depthRow.clone();

  double depthOf(Vector3 p) => _depthRow.dot(Vector4(p.x, p.y, p.z, 1));
}
