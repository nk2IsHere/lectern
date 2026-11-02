// The joint value's snapshot codec.
part of 'mixer.dart';

/// Adds the joint value codec to [reg] (by identity: the engine's held
/// values are written in place, and which list holds which value matters).
void registerMixerSnap(SnapRegistry reg) {
  reg.codec<JointValue>(
    'chore.JointValue',
    writeNew: (w, o) {
      // A skeleton joint's rest value: by its skeleton and joint.
      if (skeletonRestOrigin(o) case (final sk, final i)) {
        w
          ..byte(2)
          ..ref(sk)
          ..uint(i);
        return;
      }
      w.byte(o.scratch ? 1 : 0);
      w.ref(o.rotation);
      w.ref(o.translation);
    },
    make: (r) {
      final kind = r.byte();
      if (kind == 2) return r.ref<SkeletonData>().joints[r.uint()].rest;
      final q = r.ref<Quaternion>(), t = r.ref<Vector3>();
      if (kind == 0) return JointValue(q, t);
      final v = JointValue._scratch();
      v.rotation.setFrom(q);
      v.translation.setFrom(t);
      return v;
    },
  );
}
