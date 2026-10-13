import 'quat.dart';

/// A `SkeletonPoseValue` (value kind 8) in a chore resource's control
/// Animation: the chore editor's per-bone pose of an agent, stored on the
/// agent's blocking resource (`mbIsAgentResource`, mFlags 0x10) beside its
/// `absoluteNode` (research/2026-10-13/REPORT-skeleton-pose-value.md).
///
/// Same class as an `.anm`'s uncompressed SkeletonPoseValue (vtable 0xc43e5c,
/// ComputeValue 0x83c6a0): bone-normalised (stored-space) transforms, one
/// full set per sample, a tangent mode per bone per sample.
class SkeletonPoseControl {
  SkeletonPoseControl({
    required this.crc,
    required this.name,
    required this.flags,
    required this.bones,
    required this.samples,
  });

  factory SkeletonPoseControl.fromJson(Map<String, Object?> v) {
    if (v[r'$type'] != 'SkeletonPoseValue') {
      throw FormatException('not a SkeletonPoseValue: ${v[r'$type']}');
    }
    final base = v['Baseclass_AnimationValueInterfaceBase'] as Map;
    final sym = base['mName'] as Map;
    final bones = [
      for (final b in (v['mBones'] as List).cast<Map>())
        PoseBone((b['mName'] as Map)[r'$sym'] as String, b['mFlags'] as int),
    ];
    List<double> d(Object? x) => [
      for (final n in x as List) (n as num).toDouble(),
    ];
    final samples = <PoseSample>[];
    for (final (i, s) in (v['mSamples'] as List).cast<Map>().indexed) {
      final values = (s['mValues'] as List).cast<Map>();
      final tangents = (s['mTangents'] as List).cast<int>();
      if (values.length != bones.length || tangents.length != bones.length) {
        throw FormatException(
          'SkeletonPoseValue sample $i: ${values.length} values, '
          '${tangents.length} tangents for ${bones.length} bones',
        );
      }
      samples.add(
        PoseSample(
          (s['mTime'] as num).toDouble(),
          (s['mRecipTimeToNextSample'] as num).toDouble(),
          [
            for (final t in values)
              (rotation: d(t['mRot']), translation: d(t['mTrans'])),
          ],
          tangents,
        ),
      );
    }
    return SkeletonPoseControl(
      crc: sym[r'$sym'] as String,
      name: (sym['name'] as String?) ?? sym[r'$sym'] as String,
      flags: base['mFlags'] as int,
      bones: bones,
      samples: samples,
    );
  }

  final String crc, name;

  /// The value's mFlags: kind 8 in the top byte; 0x200 homogeneous (not read
  /// for SPV: each BoneEntry carries its own, 0x83cea0); 0x10000 additive;
  /// 0x1 disabled (parked, 0x6b3710).
  final int flags;
  final List<PoseBone> bones;
  final List<PoseSample> samples;

  int get kind => (flags >>> 24) & 0xFF;
  bool get additive => flags & 0x10000 != 0;
  bool get disabled => flags & 0x1 != 0;

  /// `SkeletonPoseValue::ComputeValue` (0x83c6a0) at [t], then the
  /// normalisation of 0x83c310 (unmirrored): one stored-space (Q, T) per
  /// [bones] entry. Null with no samples (the value writes nothing).
  ///
  /// - before the first sample, or one sample: the first; at or after the
  ///   last: the last (0x83c703..0x83c734);
  /// - else bisection (lo = last sample with time ≤ t) and
  ///   u = (t − lo.time) · lo.mRecipTimeToNextSample (0x83c739..0x83c7b7);
  /// - per bone, from lo's and hi's tangent for that bone:
  ///   both 2 → lerp T, slerp Q (0x675b10); else lo 1 → hold lo; else
  ///   uniform Catmull-Rom (0x56b470/0x56b500: T by the 0x56ad80 cubic with
  ///   u clamped to [0, 1], Q by the 0x677420 nlerp pyramid) with
  ///   p0 = lo 4: hi | lo 3: sample lo−1 (lo at the start) | else
  ///   reflect(lo about hi), p3 = hi 4: lo | hi 3: sample hi+1 (hi at the
  ///   end) | else reflect(hi about lo); reflect(a about b) =
  ///   (slerp(b.q, a.q, 2), b.t + 2(a.t − b.t)) (0x83c931..0x83cbbd).
  List<({List<double> rotation, List<double> translation})>? sample(double t) {
    final s = samples;
    if (s.isEmpty) return null;
    List<({List<double> rotation, List<double> translation})> raw;
    if (s.first.time > t || s.length == 1) {
      raw = s.first.values;
    } else if (t >= s.last.time) {
      raw = s.last.values;
    } else {
      var lo = 0, hi = s.length - 1;
      while (hi - lo > 1) {
        final mid = (lo + hi) >> 1;
        if (t >= s[mid].time) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final u = (t - s[lo].time) * s[lo].recip;
      raw = [
        for (var i = 0; i < s[hi].values.length; i++) _segment(s, lo, hi, i, u),
      ];
    }
    return [
      for (final v in raw)
        (rotation: qnormalize(v.rotation), translation: v.translation),
    ];
  }

  static ({List<double> rotation, List<double> translation}) _segment(
    List<PoseSample> s,
    int lo,
    int hi,
    int i,
    double u,
  ) {
    final a = s[lo].values[i], b = s[hi].values[i];
    final lt = s[lo].tangents[i], ht = s[hi].tangents[i];
    if (lt == 2 && ht == 2) {
      return (
        rotation: qslerp(a.rotation, b.rotation, u),
        translation: [
          for (var k = 0; k < 3; k++)
            a.translation[k] + (b.translation[k] - a.translation[k]) * u,
        ],
      );
    }
    if (lt == 1) return a;
    final p0 = switch (lt) {
      4 => b,
      3 => hi - 2 >= 0 ? s[lo - 1].values[i] : a,
      _ => _reflect(a, b),
    };
    final p3 = switch (ht) {
      4 => a,
      3 => hi + 1 < s.length ? s[hi + 1].values[i] : b,
      _ => _reflect(b, a),
    };
    final uc = u.clamp(0.0, 1.0);
    return (
      rotation: qcatmullRom(
        p0.rotation,
        a.rotation,
        b.rotation,
        p3.rotation,
        u,
      ),
      translation: [
        for (var k = 0; k < 3; k++)
          _cr(
            p0.translation[k],
            a.translation[k],
            b.translation[k],
            p3.translation[k],
            uc,
          ),
      ],
    );
  }

  /// [a] reflected about [b]: lerp(b, a, 2) on T, slerp(b, a, 2) on Q.
  static ({List<double> rotation, List<double> translation}) _reflect(
    ({List<double> rotation, List<double> translation}) a,
    ({List<double> rotation, List<double> translation}) b,
  ) => (
    rotation: qslerp(b.rotation, a.rotation, 2),
    translation: [
      for (var k = 0; k < 3; k++)
        b.translation[k] + (a.translation[k] - b.translation[k]) * 2,
    ],
  );

  /// The 0x56ad80 coefficients, Horner form (0x56b500).
  static double _cr(double p0, double p1, double p2, double p3, double u) {
    final a = -0.5 * p0 + 1.5 * p1 - 1.5 * p2 + 0.5 * p3;
    final b = p0 - 2.5 * p1 + 2 * p2 - 0.5 * p3;
    final c = -0.5 * p0 + 0.5 * p2;
    return ((a * u + b) * u + c) * u + p1;
  }
}

/// `SkeletonPoseValue::BoneEntry`: the bone's Symbol and flags (0x200:
/// homogeneous, the bone-length S and rotation adjust R apply; clear: the
/// per-axis mAnimTranslationScale, 0x83cea0 → 0x68c790).
class PoseBone {
  const PoseBone(this.crc, this.flags);
  final String crc;
  final int flags;
  bool get homogeneous => flags & 0x200 != 0;
}

/// `SkeletonPoseValue::Sample` (40 bytes in memory: time +0, recip +4,
/// `DCArray<Transform>` +8, `DCArray<int>` tangents +0x18).
class PoseSample {
  const PoseSample(this.time, this.recip, this.values, this.tangents);
  final double time;

  /// `mRecipTimeToNextSample`: 1/(next.time − time) when that is > 1e-4,
  /// 0 otherwise, 1 on the last sample (0x83c280; every S1 chore SPV agrees).
  final double recip;
  final List<({List<double> rotation, List<double> translation})> values;
  final List<int> tangents;
}
