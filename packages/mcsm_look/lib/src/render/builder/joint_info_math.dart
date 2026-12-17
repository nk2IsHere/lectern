import 'dart:typed_data';

import 'package:vector_math/vector_math.dart' show Matrix4;

/// The JointInfo floats of one palette from the agent's world, its posed
/// joints in place in a joint table and the rig's inverse binds.
abstract final class JointInfoMath {
  static final _wp = Float32List(16);

  /// Writes [joints] joints into [out] from float [outAt], 16 floats each.
  /// Joint k is `w · posed · bind`, where posed is the joint of index
  /// `idx[k]` at [at] + 16 × index in [table] and bind is the k-th 16 floats
  /// of [binds], as two Matrix4 products, each rounded to floats as Matrix4's
  /// storage keeps them, then row 2 and column 2 negated
  /// (MirroredCamera.mirrored). A joint without a table or of index −1 is the
  /// identity, as is a missing bind. Posed's last row is taken as (0, 0, 0,
  /// 1).
  static void write(
    Float32List out,
    int outAt,
    int joints,
    Float32List w,
    Float32List? table,
    int at,
    Int32List? idx,
    Float32List? binds,
  ) {
    // The world's entries in locals once, wRC at row R and column C.
    final w00 = w[0], w10 = w[1], w20 = w[2], w30 = w[3];
    final w01 = w[4], w11 = w[5], w21 = w[6], w31 = w[7];
    final w02 = w[8], w12 = w[9], w22 = w[10], w32 = w[11];
    final w03 = w[12], w13 = w[13], w23 = w[14], w33 = w[15];
    final wp = _wp, id = _identity;
    final bindCount = binds == null ? 0 : binds.length >> 4;
    for (var k = 0; k < joints; k++) {
      // The first three rows of posed, pRC at row R and column C.
      double p00 = 1.0,
          p01 = 0.0,
          p02 = 0.0,
          p03 = 0.0,
          p10 = 0.0,
          p11 = 1.0,
          p12 = 0.0,
          p13 = 0.0,
          p20 = 0.0,
          p21 = 0.0,
          p22 = 1.0,
          p23 = 0.0;
      final i = table == null || idx == null ? -1 : idx[k];
      if (i >= 0) {
        final t = table!, o = at + i * 16;
        p00 = t[o + 0];
        p10 = t[o + 1];
        p20 = t[o + 2];
        p01 = t[o + 4];
        p11 = t[o + 5];
        p21 = t[o + 6];
        p02 = t[o + 8];
        p12 = t[o + 9];
        p22 = t[o + 10];
        p03 = t[o + 12];
        p13 = t[o + 13];
        p23 = t[o + 14];
      }
      // w · posed, rounded to floats as Matrix4's storage keeps it.
      wp[0] = w00 * p00 + w01 * p10 + w02 * p20 + w03 * 0.0;
      wp[1] = w10 * p00 + w11 * p10 + w12 * p20 + w13 * 0.0;
      wp[2] = w20 * p00 + w21 * p10 + w22 * p20 + w23 * 0.0;
      wp[3] = w30 * p00 + w31 * p10 + w32 * p20 + w33 * 0.0;
      wp[4] = w00 * p01 + w01 * p11 + w02 * p21 + w03 * 0.0;
      wp[5] = w10 * p01 + w11 * p11 + w12 * p21 + w13 * 0.0;
      wp[6] = w20 * p01 + w21 * p11 + w22 * p21 + w23 * 0.0;
      wp[7] = w30 * p01 + w31 * p11 + w32 * p21 + w33 * 0.0;
      wp[8] = w00 * p02 + w01 * p12 + w02 * p22 + w03 * 0.0;
      wp[9] = w10 * p02 + w11 * p12 + w12 * p22 + w13 * 0.0;
      wp[10] = w20 * p02 + w21 * p12 + w22 * p22 + w23 * 0.0;
      wp[11] = w30 * p02 + w31 * p12 + w32 * p22 + w33 * 0.0;
      wp[12] = w00 * p03 + w01 * p13 + w02 * p23 + w03 * 1.0;
      wp[13] = w10 * p03 + w11 * p13 + w12 * p23 + w13 * 1.0;
      wp[14] = w20 * p03 + w21 * p13 + w22 * p23 + w23 * 1.0;
      wp[15] = w30 * p03 + w31 * p13 + w32 * p23 + w33 * 1.0;
      final q00 = wp[0], q10 = wp[1], q20 = wp[2], q30 = wp[3];
      final q01 = wp[4], q11 = wp[5], q21 = wp[6], q31 = wp[7];
      final q02 = wp[8], q12 = wp[9], q22 = wp[10], q32 = wp[11];
      final q03 = wp[12], q13 = wp[13], q23 = wp[14], q33 = wp[15];
      final b = k < bindCount ? binds! : id;
      final c = k < bindCount ? k * 16 : 0;
      final o = outAt + k * 16;
      // Times the bind, then row 2 and column 2 negated.
      final b00 = b[c], b10 = b[c + 1], b20 = b[c + 2], b30 = b[c + 3];
      out[o + 0] = q00 * b00 + q01 * b10 + q02 * b20 + q03 * b30;
      out[o + 1] = q10 * b00 + q11 * b10 + q12 * b20 + q13 * b30;
      out[o + 2] = -1.0 * (q20 * b00 + q21 * b10 + q22 * b20 + q23 * b30);
      out[o + 3] = q30 * b00 + q31 * b10 + q32 * b20 + q33 * b30;
      final b01 = b[c + 4], b11 = b[c + 5], b21 = b[c + 6], b31 = b[c + 7];
      out[o + 4] = q00 * b01 + q01 * b11 + q02 * b21 + q03 * b31;
      out[o + 5] = q10 * b01 + q11 * b11 + q12 * b21 + q13 * b31;
      out[o + 6] = -1.0 * (q20 * b01 + q21 * b11 + q22 * b21 + q23 * b31);
      out[o + 7] = q30 * b01 + q31 * b11 + q32 * b21 + q33 * b31;
      final b02 = b[c + 8], b12 = b[c + 9], b22 = b[c + 10];
      final b32 = b[c + 11];
      out[o + 8] = -1.0 * (q00 * b02 + q01 * b12 + q02 * b22 + q03 * b32);
      out[o + 9] = -1.0 * (q10 * b02 + q11 * b12 + q12 * b22 + q13 * b32);
      out[o + 10] = q20 * b02 + q21 * b12 + q22 * b22 + q23 * b32;
      out[o + 11] = -1.0 * (q30 * b02 + q31 * b12 + q32 * b22 + q33 * b32);
      final b03 = b[c + 12], b13 = b[c + 13], b23 = b[c + 14];
      final b33 = b[c + 15];
      out[o + 12] = q00 * b03 + q01 * b13 + q02 * b23 + q03 * b33;
      out[o + 13] = q10 * b03 + q11 * b13 + q12 * b23 + q13 * b33;
      out[o + 14] = -1.0 * (q20 * b03 + q21 * b13 + q22 * b23 + q23 * b33);
      out[o + 15] = q30 * b03 + q31 * b13 + q32 * b23 + q33 * b33;
    }
  }

  static final _identity = Matrix4.identity().storage;

  // alloc-cold: once per agent palette
  /// [binds]' floats in one list, 16 a bind in Matrix4's order.
  static Float32List? bindFloats(List<Matrix4>? binds) {
    if (binds == null) return null;
    final out = Float32List(binds.length * 16);
    for (var k = 0; k < binds.length; k++) {
      out.setAll(k * 16, binds[k].storage);
    }
    return out;
  }
}
