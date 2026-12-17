import 'dart:math' as math;
import 'dart:typed_data';

/// The caster box of an S1 agent (formats/telltale/visual/shadows.md "View
/// culling"), the posed box of its palette spheres in its root space and the
/// box's eight corners through its world. These are vector_math's float32
/// operations of `Matrix4.multiply`, `transform3`, `Vector3.sub`, `add`,
/// `min` and `max` in the same order.
abstract final class CasterBoxMath {
  static var _skins = Float32List(12 * 64);
  static final _v = Float32List(9);

  /// Writes the posed box into [box] as min x, y, z then max x, y, z. Sphere
  /// e of [spheres] (centre x, y, z and radius, 4 floats each) goes through
  /// the skin of bone `bones[e]`, none for −1. A bone's skin is its posed
  /// joint × its bind, the 16 floats at 16 × bone of [binds]. Bone k's posed
  /// joint is the joint of index `idx[k]` at [at] + 16 × index in [table],
  /// its last row taken as (0, 0, 0, 1), and the identity without a table or
  /// for index −1. Returns false and leaves [box] as it was when no sphere has
  /// a bone.
  static bool posedBox(
    Float32List box,
    Float32List spheres,
    Int32List bones,
    Float32List binds,
    Float32List? table,
    int at,
    Int32List? idx,
  ) {
    final count = binds.length >> 4;
    // alloc: a rig of more bones than any before
    if (_skins.length < count * 12) _skins = Float32List(count * 24);
    final s = _skins, v = _v;
    for (var k = 0; k < count; k++) {
      _skinOf(s, k, binds, table, at, idx);
    }
    var any = false;
    for (var e = 0; e < bones.length; e++) {
      final k = bones[e];
      if (k < 0) continue;
      final cx = spheres[e * 4], cy = spheres[e * 4 + 1];
      final cz = spheres[e * 4 + 2], r = spheres[e * 4 + 3];
      final o = k * 12;
      // transform3 of the centre, each coordinate rounded as Vector3 keeps
      // it.
      v[0] = (s[o] * cx) + (s[o + 3] * cy) + (s[o + 6] * cz) + s[o + 9];
      v[1] = (s[o + 1] * cx) + (s[o + 4] * cy) + (s[o + 7] * cz) + s[o + 10];
      v[2] = (s[o + 2] * cx) + (s[o + 5] * cy) + (s[o + 8] * cz) + s[o + 11];
      // c − r and c + r.
      v[3] = v[0] - r;
      v[4] = v[1] - r;
      v[5] = v[2] - r;
      v[6] = v[0] + r;
      v[7] = v[1] + r;
      v[8] = v[2] + r;
      if (!any) {
        box
          ..[0] = v[3]
          ..[1] = v[4]
          ..[2] = v[5]
          ..[3] = v[6]
          ..[4] = v[7]
          ..[5] = v[8];
        any = true;
      } else {
        box
          ..[0] = math.min(box[0], v[3])
          ..[1] = math.min(box[1], v[4])
          ..[2] = math.min(box[2], v[5])
          ..[3] = math.max(box[3], v[6])
          ..[4] = math.max(box[4], v[7])
          ..[5] = math.max(box[5], v[8]);
      }
    }
    return any;
  }

  /// Writes the first three rows of bone [k]'s skin into [s] at 12 × [k],
  /// column by column (entries 0, 1, 2 of `Matrix4`'s storage, then 4, 5, 6,
  /// 8, 9, 10 and 12, 13, 14).
  static void _skinOf(
    Float32List s,
    int k,
    Float32List binds,
    Float32List? table,
    int at,
    Int32List? idx,
  ) {
    // The posed joint's first three rows, mRC at row R and column C.
    double m00 = 1.0,
        m01 = 0.0,
        m02 = 0.0,
        m03 = 0.0,
        m10 = 0.0,
        m11 = 1.0,
        m12 = 0.0,
        m13 = 0.0,
        m20 = 0.0,
        m21 = 0.0,
        m22 = 1.0,
        m23 = 0.0;
    final i = table == null || idx == null ? -1 : idx[k];
    if (i >= 0) {
      final t = table!, o = at + i * 16;
      m00 = t[o];
      m10 = t[o + 1];
      m20 = t[o + 2];
      m01 = t[o + 4];
      m11 = t[o + 5];
      m21 = t[o + 6];
      m02 = t[o + 8];
      m12 = t[o + 9];
      m22 = t[o + 10];
      m03 = t[o + 12];
      m13 = t[o + 13];
      m23 = t[o + 14];
    }
    final c = k * 16, o = k * 12;
    final n00 = binds[c], n10 = binds[c + 1], n20 = binds[c + 2];
    final n30 = binds[c + 3], n01 = binds[c + 4], n11 = binds[c + 5];
    final n21 = binds[c + 6], n31 = binds[c + 7], n02 = binds[c + 8];
    final n12 = binds[c + 9], n22 = binds[c + 10], n32 = binds[c + 11];
    final n03 = binds[c + 12], n13 = binds[c + 13], n23 = binds[c + 14];
    final n33 = binds[c + 15];
    // Rows 0 to 2 of posed × bind. Row 3 is not read.
    s[o] = (m00 * n00) + (m01 * n10) + (m02 * n20) + (m03 * n30);
    s[o + 1] = (m10 * n00) + (m11 * n10) + (m12 * n20) + (m13 * n30);
    s[o + 2] = (m20 * n00) + (m21 * n10) + (m22 * n20) + (m23 * n30);
    s[o + 3] = (m00 * n01) + (m01 * n11) + (m02 * n21) + (m03 * n31);
    s[o + 4] = (m10 * n01) + (m11 * n11) + (m12 * n21) + (m13 * n31);
    s[o + 5] = (m20 * n01) + (m21 * n11) + (m22 * n21) + (m23 * n31);
    s[o + 6] = (m00 * n02) + (m01 * n12) + (m02 * n22) + (m03 * n32);
    s[o + 7] = (m10 * n02) + (m11 * n12) + (m12 * n22) + (m13 * n32);
    s[o + 8] = (m20 * n02) + (m21 * n12) + (m22 * n22) + (m23 * n32);
    s[o + 9] = (m00 * n03) + (m01 * n13) + (m02 * n23) + (m03 * n33);
    s[o + 10] = (m10 * n03) + (m11 * n13) + (m12 * n23) + (m13 * n33);
    s[o + 11] = (m20 * n03) + (m21 * n13) + (m22 * n23) + (m23 * n33);
  }

  /// Writes the agent's world [w] (16 floats, column-major) times the render
  /// scale [sx], [sy], [sz] into [out], as `Matrix4.scaleByVector3` scales a
  /// copy of it.
  static void scaledWorld(
    Float32List out,
    Float32List w,
    double sx,
    double sy,
    double sz,
  ) {
    for (var i = 0; i < 4; i++) {
      out[i] = w[i] * sx;
      out[4 + i] = w[4 + i] * sy;
      out[8 + i] = w[8 + i] * sz;
      out[12 + i] = w[12 + i] * 1.0;
    }
  }

  /// Returns true when [w], a world as [scaledWorld] writes it, places a box.
  /// It does unless its determinant's magnitude, as `Matrix4.determinant`
  /// computes it, is under 1e-12.
  static bool places(Float32List w) {
    final d01x01 = w[0] * w[5] - w[1] * w[4];
    final d01x02 = w[0] * w[6] - w[2] * w[4];
    final d01x03 = w[0] * w[7] - w[3] * w[4];
    final d01x12 = w[1] * w[6] - w[2] * w[5];
    final d01x13 = w[1] * w[7] - w[3] * w[5];
    final d01x23 = w[2] * w[7] - w[3] * w[6];
    final d201x012 = w[8] * d01x12 - w[9] * d01x02 + w[10] * d01x01;
    final d201x013 = w[8] * d01x13 - w[9] * d01x03 + w[11] * d01x01;
    final d201x023 = w[8] * d01x23 - w[10] * d01x03 + w[11] * d01x02;
    final d201x123 = w[9] * d01x23 - w[10] * d01x13 + w[11] * d01x12;
    final det =
        -d201x123 * w[12] +
        d201x023 * w[13] -
        d201x013 * w[14] +
        d201x012 * w[15];
    return !(det.abs() < 1e-12);
  }

  /// Writes the eight corners of [box] (min x, y, z, max x, y, z) through
  /// [w] into [out] from [o], x, y and z a corner, in the exe's order as
  /// `exeCornersInto` gives it. The corners c0 to c3 are (mnx, mny, mnz),
  /// (mnx, mny, mxz), (mnx, mxy, mxz) and (mnx, mxy, mnz), and c4 to c7 the
  /// same with mxx.
  static void corners(Float32List out, int o, Float32List box, Float32List w) {
    for (var i = 0; i < 8; i++) {
      final x = i < 4 ? box[0] : box[3];
      final yz = i & 3;
      final y = yz < 2 ? box[1] : box[4];
      final z = yz == 0 || yz == 3 ? box[2] : box[5];
      final p = o + i * 3;
      out[p] = (w[0] * x) + (w[4] * y) + (w[8] * z) + w[12];
      out[p + 1] = (w[1] * x) + (w[5] * y) + (w[9] * z) + w[13];
      out[p + 2] = (w[2] * x) + (w[6] * y) + (w[10] * z) + w[14];
    }
  }
}
