import 'dart:typed_data';

import 'joint_binds.dart';

/// Poses one skeleton into its joints in the agent's root space and their
/// skin rows. A joint's local matrix is `Matrix4.setFromTranslationRotation`
/// of its value. A root's joint is the identity times its local matrix and
/// any other joint its parent's joint times its local matrix. Each product
/// has `Matrix4.multiply`'s order of operations and each matrix is rounded
/// to float32, as a `Matrix4` keeps it.
final class JointKernel {
  /// The local matrix of the joint in work.
  final _l = Float32List(16);

  /// Writes the joints of bind row [b] of [v] into [joints] from [jointsAt],
  /// 16 floats a joint column by column. A joint's value is slot `slot` of
  /// [pose], 7 floats a slot from [poseAt], or its rest value for a slot
  /// of -1 or at or past [poseSlots]. With [skin], it also writes the first
  /// three rows of each joint times its inverse rest chain into [skin] from
  /// [skinAt], 12 floats a joint.
  void pose(
    JointBindViews v,
    int b,
    Float32List pose,
    int poseAt,
    int poseSlots,
    Float32List joints,
    int jointsAt,
    Float32List? skin,
    int skinAt,
  ) {
    final n = v.count[b];
    final order = v.order, parents = v.parent, slots = v.slot;
    final o0 = v.orderAt[b], p0 = v.parentAt[b], s0 = v.slotAt[b];
    final rest = v.rest, r0 = v.restAt[b];
    final l = _l;
    for (var i = 0; i < n; i++) {
      final k = order[o0 + i];
      final slot = slots[s0 + k];
      final double x, y, z, w, tx, ty, tz;
      if (slot >= 0 && slot < poseSlots) {
        final o = poseAt + slot * 7;
        x = pose[o];
        y = pose[o + 1];
        z = pose[o + 2];
        w = pose[o + 3];
        tx = pose[o + 4];
        ty = pose[o + 5];
        tz = pose[o + 6];
      } else {
        final o = r0 + k * 7;
        x = rest[o];
        y = rest[o + 1];
        z = rest[o + 2];
        w = rest[o + 3];
        tx = rest[o + 4];
        ty = rest[o + 5];
        tz = rest[o + 6];
      }
      final x2 = x + x, y2 = y + y, z2 = z + z;
      final xx = x * x2, xy = x * y2, xz = x * z2;
      final yy = y * y2, yz = y * z2, zz = z * z2;
      final wx = w * x2, wy = w * y2, wz = w * z2;
      l[0] = 1.0 - (yy + zz);
      l[1] = xy + wz;
      l[2] = xz - wy;
      l[3] = 0.0;
      l[4] = xy - wz;
      l[5] = 1.0 - (xx + zz);
      l[6] = yz + wx;
      l[7] = 0.0;
      l[8] = xz + wy;
      l[9] = yz - wx;
      l[10] = 1.0 - (xx + yy);
      l[11] = 0.0;
      l[12] = tx;
      l[13] = ty;
      l[14] = tz;
      l[15] = 1.0;
      final parent = parents[p0 + k];
      if (parent < 0) {
        product(_identity, 0, l, 0, joints, jointsAt + k * 16);
      } else {
        product(
          joints,
          jointsAt + parent * 16,
          l,
          0,
          joints,
          jointsAt + k * 16,
        );
      }
    }
    if (skin == null) return;
    final inv = v.inverse, i0 = v.inverseAt[b];
    for (var k = 0; k < n; k++) {
      _skinRows(
        joints,
        jointsAt + k * 16,
        inv,
        i0 + k * 16,
        skin,
        skinAt + k * 12,
      );
    }
  }

  /// Writes `a × n` into [out] from [to], [a] from [at] and [n] from [nt],
  /// 16 floats each column by column, in `Matrix4.multiply`'s order.
  @pragma('vm:prefer-inline')
  static void product(
    Float32List a,
    int at,
    Float32List n,
    int nt,
    Float32List out,
    int to,
  ) {
    final m00 = a[at], m10 = a[at + 1], m20 = a[at + 2], m30 = a[at + 3];
    final m01 = a[at + 4], m11 = a[at + 5], m21 = a[at + 6], m31 = a[at + 7];
    final m02 = a[at + 8], m12 = a[at + 9], m22 = a[at + 10], m32 = a[at + 11];
    final m03 = a[at + 12], m13 = a[at + 13], m23 = a[at + 14];
    final m33 = a[at + 15];
    final n00 = n[nt], n10 = n[nt + 1], n20 = n[nt + 2], n30 = n[nt + 3];
    final n01 = n[nt + 4], n11 = n[nt + 5], n21 = n[nt + 6], n31 = n[nt + 7];
    final n02 = n[nt + 8], n12 = n[nt + 9], n22 = n[nt + 10];
    final n32 = n[nt + 11];
    final n03 = n[nt + 12], n13 = n[nt + 13], n23 = n[nt + 14];
    final n33 = n[nt + 15];
    out[to] = (m00 * n00) + (m01 * n10) + (m02 * n20) + (m03 * n30);
    out[to + 4] = (m00 * n01) + (m01 * n11) + (m02 * n21) + (m03 * n31);
    out[to + 8] = (m00 * n02) + (m01 * n12) + (m02 * n22) + (m03 * n32);
    out[to + 12] = (m00 * n03) + (m01 * n13) + (m02 * n23) + (m03 * n33);
    out[to + 1] = (m10 * n00) + (m11 * n10) + (m12 * n20) + (m13 * n30);
    out[to + 5] = (m10 * n01) + (m11 * n11) + (m12 * n21) + (m13 * n31);
    out[to + 9] = (m10 * n02) + (m11 * n12) + (m12 * n22) + (m13 * n32);
    out[to + 13] = (m10 * n03) + (m11 * n13) + (m12 * n23) + (m13 * n33);
    out[to + 2] = (m20 * n00) + (m21 * n10) + (m22 * n20) + (m23 * n30);
    out[to + 6] = (m20 * n01) + (m21 * n11) + (m22 * n21) + (m23 * n31);
    out[to + 10] = (m20 * n02) + (m21 * n12) + (m22 * n22) + (m23 * n32);
    out[to + 14] = (m20 * n03) + (m21 * n13) + (m22 * n23) + (m23 * n33);
    out[to + 3] = (m30 * n00) + (m31 * n10) + (m32 * n20) + (m33 * n30);
    out[to + 7] = (m30 * n01) + (m31 * n11) + (m32 * n21) + (m33 * n31);
    out[to + 11] = (m30 * n02) + (m31 * n12) + (m32 * n22) + (m33 * n32);
    out[to + 15] = (m30 * n03) + (m31 * n13) + (m32 * n23) + (m33 * n33);
  }

  /// Writes the first three rows of `a × n` into [out] from [to], row by
  /// row, [a] from [at] and [n] from [nt] column by column.
  @pragma('vm:prefer-inline')
  static void _skinRows(
    Float32List a,
    int at,
    Float32List n,
    int nt,
    Float32List out,
    int to,
  ) {
    final m00 = a[at], m10 = a[at + 1], m20 = a[at + 2];
    final m01 = a[at + 4], m11 = a[at + 5], m21 = a[at + 6];
    final m02 = a[at + 8], m12 = a[at + 9], m22 = a[at + 10];
    final m03 = a[at + 12], m13 = a[at + 13], m23 = a[at + 14];
    final n00 = n[nt], n10 = n[nt + 1], n20 = n[nt + 2], n30 = n[nt + 3];
    final n01 = n[nt + 4], n11 = n[nt + 5], n21 = n[nt + 6], n31 = n[nt + 7];
    final n02 = n[nt + 8], n12 = n[nt + 9], n22 = n[nt + 10];
    final n32 = n[nt + 11];
    final n03 = n[nt + 12], n13 = n[nt + 13], n23 = n[nt + 14];
    final n33 = n[nt + 15];
    out[to] = (m00 * n00) + (m01 * n10) + (m02 * n20) + (m03 * n30);
    out[to + 1] = (m00 * n01) + (m01 * n11) + (m02 * n21) + (m03 * n31);
    out[to + 2] = (m00 * n02) + (m01 * n12) + (m02 * n22) + (m03 * n32);
    out[to + 3] = (m00 * n03) + (m01 * n13) + (m02 * n23) + (m03 * n33);
    out[to + 4] = (m10 * n00) + (m11 * n10) + (m12 * n20) + (m13 * n30);
    out[to + 5] = (m10 * n01) + (m11 * n11) + (m12 * n21) + (m13 * n31);
    out[to + 6] = (m10 * n02) + (m11 * n12) + (m12 * n22) + (m13 * n32);
    out[to + 7] = (m10 * n03) + (m11 * n13) + (m12 * n23) + (m13 * n33);
    out[to + 8] = (m20 * n00) + (m21 * n10) + (m22 * n20) + (m23 * n30);
    out[to + 9] = (m20 * n01) + (m21 * n11) + (m22 * n21) + (m23 * n31);
    out[to + 10] = (m20 * n02) + (m21 * n12) + (m22 * n22) + (m23 * n32);
    out[to + 11] = (m20 * n03) + (m21 * n13) + (m22 * n23) + (m23 * n33);
  }

  static final _identity = Float32List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;
}
