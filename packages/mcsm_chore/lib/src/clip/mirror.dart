import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart';

// Mirrored playback (see formats/telltale/visual/animation.md, "Mirroring").
//
// A chore resource with mFlags & 0x10000 gives its controller a mirror flag.
// Only the skeletal pose values read it: each maps every bone to its skeleton
// entry's mMirrorBoneIndex (−1 drops the bone) and reflects the evaluated
// stored-space value in the x = 0 plane before the bone rule.
// KeyframedValue<Transform> (bone, mover and root values) and properties
// never read it in S1; Minecraft2.exe mirrors the absolute mover too.

/// The reflection in the x = 0 plane in stored (bone-normalised) space:
/// T.x, Q.y and Q.z negated.
JointValue mirrorStored(JointValue v) => JointValue(
  Quaternion(v.rotation.x, -v.rotation.y, -v.rotation.z, v.rotation.w),
  Vector3(-v.translation.x, v.translation.y, v.translation.z),
);

/// The bone rule (see formats/telltale/visual/animation.md, "Animation →
/// bone transforms"): local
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
