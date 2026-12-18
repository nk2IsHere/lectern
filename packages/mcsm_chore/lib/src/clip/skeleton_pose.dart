import 'quat.dart';

/// A `SkeletonPoseValue` (value kind 8) in a chore resource's control
/// Animation: the chore editor's per-bone pose of an agent, stored on the
/// agent's blocking resource (`mbIsAgentResource`, mFlags 0x10) beside its
/// `absoluteNode`.
///
/// Same class as an `.anm`'s uncompressed SkeletonPoseValue: bone-normalised
/// (stored-space) transforms, one full set per sample, a tangent mode per bone
/// per sample (see formats/telltale/chore-values.md, "Chore
/// `SkeletonPoseValue`").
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
  /// for SPV: each BoneEntry carries its own); 0x10000 additive; 0x1
  /// disabled (parked).
  final int flags;
  final List<PoseBone> bones;
  final List<PoseSample> samples;

  int get kind => (flags >>> 24) & 0xFF;
  bool get additive => flags & 0x10000 != 0;
  bool get disabled => flags & 0x1 != 0;

  /// `SkeletonPoseValue::ComputeValue` at [t], then its normalisation
  /// (unmirrored): one stored-space (Q, T) per [bones] entry. Null with no
  /// samples (the value writes nothing). The first sample holds before it,
  /// the last at and after it; between, per bone, both tangents 2 lerp T and
  /// slerp Q, a lo 1 holds, anything else is uniform Catmull-Rom with
  /// reflected or neighbouring control points (see
  /// formats/telltale/chore-values.md, "Chore `SkeletonPoseValue`").
  List<({List<double> rotation, List<double> translation})>? sample(double t) {
    final s = samples;
    if (s.isEmpty) return null;
    // The last answer again for the same place. A held pose asks every frame,
    // and each ask made its lists and records (perf). The values are not
    // written.
    final place = placeOf(t);
    if (_sampled case final had? when place == _sampledAt) return had;
    _sampledAt = place;
    return _sampled = _sample(t);
  }

  /// Where [t] falls for [sample], -infinity before the first sample or with
  /// one, infinity at or past the last and [t] itself between. The values
  /// are the same at the same place, and at every time of either infinite
  /// one.
  double placeOf(double t) {
    final s = samples;
    return s.isEmpty || s.first.time > t || s.length == 1
        ? double.negativeInfinity
        : t >= s.last.time
        ? double.infinity
        : t;
  }

  double _sampledAt = double.nan;
  List<({List<double> rotation, List<double> translation})>? _sampled;

  List<({List<double> rotation, List<double> translation})> _sample(double t) {
    final s = samples;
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

  /// The exe's Catmull-Rom cubic coefficients, Horner form.
  static double _cr(double p0, double p1, double p2, double p3, double u) {
    final a = -0.5 * p0 + 1.5 * p1 - 1.5 * p2 + 0.5 * p3;
    final b = p0 - 2.5 * p1 + 2 * p2 - 0.5 * p3;
    final c = -0.5 * p0 + 0.5 * p2;
    return ((a * u + b) * u + c) * u + p1;
  }
}

/// `SkeletonPoseValue::BoneEntry`: the bone's Symbol and flags (0x200:
/// homogeneous, the bone-length S and rotation adjust R apply; clear: the
/// per-axis mAnimTranslationScale).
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
  /// 0 otherwise, 1 on the last sample (every S1 chore SPV agrees).
  final double recip;
  final List<({List<double> rotation, List<double> translation})> values;
  final List<int> tangents;
}
