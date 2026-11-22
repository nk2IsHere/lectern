// A clip converted for one skeleton, played on another.
part of 'clip.dart';

/// A bone's S and R (see formats/telltale/visual/animation.md, "Animation →
/// bone transforms") from its `localPos` [p] and `mAnimTranslationScale`
/// [a], in double as the converter's BoneAdjust computes them: S, then R as
/// (x, y, z, w).
(double, double, double, double, double) _boneRule(Vector3 p, Vector3 a) {
  final px = p.x, py = p.y, pz = p.z;
  final l = math.sqrt(px * px + py * py + pz * pz);
  if (!(l > 1e-6)) return (1, 0, 0, 0, 1);
  final nx = px / l, ny = py / l, nz = pz / l;
  final d0 = nx / a.x, d1 = ny / a.y, d2 = nz / a.z;
  final dl = math.sqrt(d0 * d0 + d1 * d1 + d2 * d2);
  final mx = d0 / dl, my = d1 / dl, mz = d2 / dl;
  final dot = nx * mx + ny * my + nz * mz;
  final cx = my * nz - mz * ny;
  final cy = mz * nx - mx * nz;
  final cz = mx * ny - my * nx;
  final cl = math.sqrt(cx * cx + cy * cy + cz * cz);
  if (!(dot < 1) || cl < 1e-12) return (l, 0, 0, 0, 1);
  final half = libm.acos(math.min(dot, 1.0)) / 2;
  final s = libm.sin(half) / cl;
  return (l, cx * s, cy * s, cz * s, libm.cos(half));
}

/// `q * v` for the unit quaternion (qx, qy, qz, qw), as the converter
/// rotates: v + w·t + u×t with t = 2·(u×v).
(double, double, double) _rotate(
  double qx,
  double qy,
  double qz,
  double qw,
  double x,
  double y,
  double z,
) {
  final tx = 2 * (qy * z - qz * y);
  final ty = 2 * (qz * x - qx * z);
  final tz = 2 * (qx * y - qy * x);
  return (
    x + qw * tx + (qy * tz - qz * ty),
    y + qw * ty + (qz * tx - qx * tz),
    z + qw * tz + (qx * ty - qy * tx),
  );
}

extension ClipRetarget on Clip {
  /// This clip, converted for another skeleton, as the clip of the skeleton
  /// whose joints are [names] with rest values [rest] and anim translation
  /// scales [animScale]: an animation names its bones, and the exe binds it
  /// to whatever skeleton plays it by those names (formats/telltale/visual/
  /// animation.md, "Animation → bone transforms"). Each
  /// pose-layer translation key goes back to the animation's stored value
  /// through this clip's bone rule and out through the target's; rotations
  /// and the additive layer (stored space) carry over as they are. Joints
  /// the target lacks are dropped; bones the animation moves that this
  /// clip's skeleton lacked ([unboundBones]) stay unmoved.
  // alloc-cold: built once per (clip, skeleton) the slice lacks, then cached.
  Clip retargeted(
    List<String> names,
    List<JointValue> rest,
    List<Vector3> animScale,
  ) {
    final rules = [
      for (var k = 0; k < names.length; k++)
        _boneRule(rest[k].translation, animScale[k]),
    ];
    Float32List carry(Float32List v, String joint, int i, int k) {
      final out = Float32List(v.length);
      final nonHomogeneous = this.nonHomogeneous.contains(joint);
      final a = i < boneAnimScale.length ? boneAnimScale[i] : Vector3(1, 1, 1);
      final b = animScale[k];
      final (ss, sx, sy, sz, sw) = _boneRule(_rest[i].translation, a);
      final (ts, tx, ty, tz, tw) = rules[k];
      for (var o = 0; o < v.length; o += 3) {
        if (nonHomogeneous) {
          // A value without flag 0x200: T = A·Ts per axis.
          out[o] = a.x == 0 ? 0 : v[o] / a.x * b.x;
          out[o + 1] = a.y == 0 ? 0 : v[o + 1] / a.y * b.y;
          out[o + 2] = a.z == 0 ? 0 : v[o + 2] / a.z * b.z;
          continue;
        }
        final (x, y, z) = _rotate(-sx, -sy, -sz, sw, v[o], v[o + 1], v[o + 2]);
        final (u, w, e) = _rotate(
          tx,
          ty,
          tz,
          tw,
          x / ss * ts,
          y / ss * ts,
          z / ss * ts,
        );
        out[o] = u;
        out[o + 1] = w;
        out[o + 2] = e;
      }
      return out;
    }

    final index = {for (final (k, n) in names.indexed) n: k};
    final pose = <String, JointTrack>{}, additive = <String, JointTrack>{};
    for (final MapEntry(key: joint, value: track) in this.pose.entries) {
      final k = index[joint];
      if (k == null) continue;
      final t = track._translation, r = track._rotation;
      pose[joint] = JointTrack._(
        t == null
            ? null
            : _Sampler(
                t.times,
                carry(t.values, joint, _index[joint]!, k),
                3,
                t.step,
              ),
        r == null ? null : _Sampler(r.times, r.values, 4, r.step),
      );
    }
    for (final MapEntry(key: joint, value: track) in this.additive.entries) {
      if (!index.containsKey(joint)) continue;
      final t = track._translation, r = track._rotation;
      additive[joint] = JointTrack._(
        t == null ? null : _Sampler(t.times, t.values, 3, t.step),
        r == null ? null : _Sampler(r.times, r.values, 4, r.step),
      );
    }
    return Clip._(
      name,
      length,
      names,
      [
        for (final v in rest)
          JointValue(Quaternion.copy(v.rotation), Vector3.copy(v.translation)),
      ],
      pose,
      additive,
      properties,
      movers,
      [for (final r in rules) r.$1],
      [for (final r in rules) Quaternion(r.$2, r.$3, r.$4, r.$5)],
      boneAnimScale: [for (final a in animScale) Vector3.copy(a)],
      nonHomogeneous: nonHomogeneous,
      boneValues: boneValues,
      additiveBoneValues: additiveBoneValues,
      unboundBones: unboundBones,
    );
  }
}
