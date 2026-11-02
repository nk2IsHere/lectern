import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart';

// Mirrored playback (research/2026-10-14/REPORT-mirror.md).
//
// A chore resource with mFlags & 0x10000 gives its controller flag 0x8000000
// (AddResources 0x6ed34e). Only the skeletal pose values read that bit:
// SkeletonPoseValue (0x83c6a0), CompressedSkeletonPoseKeys (0x843910) and
// SkeletonPoseCompoundValue (0x7e4750, not a serialized S1 type). Each maps
// every bone to its skeleton entry's mMirrorBoneIndex (0x83c200, 0x843600;
// −1 drops the bone) and reflects the evaluated stored-space value in the
// x = 0 plane before the bone rule. KeyframedValue<Transform> (0x5bdde0: kind-3 bone,
// kind-4 mover, kind-9 root values) and properties never read it.

/// The reflection in the x = 0 plane in stored (bone-normalised) space:
/// T.x, Q.y and Q.z negated (0x83c310 sign −1.0 at 0xc2d028; CSPK 0x844425,
/// sign vector 0xc5a910).
JointValue mirrorStored(JointValue v) => JointValue(
  Quaternion(v.rotation.x, -v.rotation.y, -v.rotation.z, v.rotation.w),
  Vector3(-v.translation.x, v.translation.y, v.translation.z),
);

/// The bone rule (visual.md "Animation → bone transforms"; 0x68cf70): local
/// Q = Qs; local T = R·(S·Ts), or A ⊙ Ts for a non-homogeneous bone
/// ([nonHomogeneous] = its mAnimTranslationScale A).
JointValue storedToLocal(
  JointValue v,
  JointOps ops, {
  Vector3? nonHomogeneous,
}) {
  final a = nonHomogeneous;
  if (a != null) {
    final t = v.translation;
    return JointValue(v.rotation, Vector3(t.x * a.x, t.y * a.y, t.z * a.z));
  }
  final t = v.translation * ops.scale;
  return JointValue(
    v.rotation,
    ops.adjust == null ? t : JointOps.rotate(ops.adjust!, t),
  );
}

/// The inverse of [storedToLocal]: Ts = R⁻¹·T / S (S ≥ 1e-6 or 1, never 0),
/// or T / A per axis (an axis with A = 0 gives 0).
JointValue localToStored(
  JointValue v,
  JointOps ops, {
  Vector3? nonHomogeneous,
}) {
  final a = nonHomogeneous;
  final t = v.translation;
  if (a != null) {
    double div(double x, double s) => s == 0 ? 0 : x / s;
    return JointValue(
      v.rotation,
      Vector3(div(t.x, a.x), div(t.y, a.y), div(t.z, a.z)),
    );
  }
  final r = ops.adjust;
  final u = r == null ? t.clone() : JointOps.rotate(r.conjugated(), t);
  return JointValue(v.rotation, u..scale(1 / ops.scale));
}
