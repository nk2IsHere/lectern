// Skeletons: joints, bone ops, and their loading from the slice.
part of 'slice_index.dart';

class SkeletonJoint {
  SkeletonJoint(
    this.name,
    this.parent,
    this.rest,
    this.resourceGroups, [
    Vector3? animTranslationScale,
    this.mirror,
  ]) : animTranslationScale = animTranslationScale ?? Vector3(1, 1, 1);
  final String name;
  final int parent;

  /// The rest local transform (`localQuat`, `localPos`).
  final JointValue rest;

  /// Resource-group membership (`AG_*` → weight).
  final Map<String, double> resourceGroups;

  /// `mAnimTranslationScale` (A in formats/telltale/visual/animation.md).
  final Vector3 animTranslationScale;

  /// `mMirrorBoneIndex`: the joint a mirrored resource writes this joint's
  /// value to (−1: none, the value is dropped). Null in
  /// skeletons sliced before it was written.
  final int? mirror;
}

/// The joint's bone S and R (see formats/telltale/visual/animation.md,
/// "Animation → bone transforms"):
/// S = |localPos| (1 under 1e-6); R rotates m = normalize(n / A) onto
/// n = localPos / S, identity when they agree.
JointOps boneOps(SkeletonJoint j) {
  final p = j.rest.translation;
  final l = p.length;
  if (l <= 1e-6) return const JointOps();
  final n = p / l;
  final a = j.animTranslationScale;
  final m = Vector3(n.x / a.x, n.y / a.y, n.z / a.z)..normalize();
  final d = n.dot(m);
  if (d >= 1 - 1e-7) return JointOps(scale: l);
  final axis = m.cross(n);
  if (axis.length < 1e-9) return JointOps(scale: l);
  return JointOps(
    scale: l,
    adjust: quatAxisAngle(axis.normalized(), libm.acos(d.clamp(-1.0, 1.0))),
  );
}

final _restOrigins = Expando<(SkeletonData, int)>('skeleton rest origin');

/// The skeleton and joint whose rest value [v] is (a pose holds them as
/// they are), or null.
(SkeletonData, int)? skeletonRestOrigin(JointValue v) => _restOrigins[v];

class SkeletonData {
  SkeletonData(this.joints) {
    for (var i = 0; i < joints.length; i++) {
      _restOrigins[joints[i].rest] = (this, i);
    }
  }
  final List<SkeletonJoint> joints;

  /// Per joint, the ops that carry stored-space additive deltas onto the
  /// local pose.
  late final List<JointOps> jointOps = [for (final j in joints) boneOps(j)];

  late final Map<String, int> _index = {
    for (final (i, j) in joints.indexed) j.name: i,
  };
  int? indexOf(String joint) => _index[joint];

  /// [indexOf] as a function, made once (a tear-off per call made a
  /// closure each time: Clip.bind takes one per clip a frame).
  late final int? Function(String joint) indexOfFn = indexOf;

  /// The joint names in order.
  late final List<String> names = [for (final j in joints) j.name];

  /// No two joints share a name (every S1 skeleton).
  late final bool uniqueNames = _index.length == joints.length;

  /// Per joint, its mirror joint (−1: none), or null when the slice predates
  /// mirror indices (reslice) — mirrored resources then play unmirrored.
  late final List<int>? mirror = joints.every((j) => j.mirror != null)
      ? [for (final j in joints) j.mirror!]
      : null;

  late final Map<String, int> _bySymbol = {
    for (final (i, j) in joints.indexed)
      RegExp(r'^[0-9a-f]{16}$').hasMatch(j.name) ? j.name : symbolOf(j.name): i,
  };

  /// The joint whose name hashes to [crc] (16 hex): SkeletonPoseValue bone
  /// entries name bones by Symbol; slice joints are
  /// named or, when unresolved, 16-hex.
  int? indexOfSymbol(String crc) => _bySymbol[crc];
}

extension SliceIndexSkeletons on SliceIndex {
  SkeletonData? _skeleton(String stem) =>
      _parseSkeleton(_json('skeletons/$stem.json'));

  static SkeletonData? _loadSkeleton(String path) => _parseSkeleton(
    jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
  );

  /// [stem]'s skeleton parsed on a worker into the skeleton cache (perf: a
  /// scene's setup asks for its agents' skeletons).
  void prefetchSkeleton(
    String stem, {
    JobPriority priority = JobPriority.preload,
  }) {
    if (_skeletons.containsKey(stem)) return;
    final f = File(sliceFile(root, 'skeletons/$stem.json'));
    if (!f.existsSync()) return;
    _prefetchInto('skeleton $stem', f.path, _loadSkeleton, (r) {
      _skeletons.putIfAbsent(stem, () => r);
    }, priority);
  }

  static SkeletonData? _parseSkeleton(Map<String, Object?>? j) {
    if (j == null) return null;
    List<double> d(Object? v) => [
      for (final x in v as List) (x as num).toDouble(),
    ];
    return SkeletonData([
      for (final x in (j['joints'] as List).cast<Map<String, Object?>>())
        SkeletonJoint(
          x['name'] as String,
          x['parent'] as int,
          () {
            final q = d(x['localQuat']), t = d(x['localPos']);
            return JointValue(
              Quaternion(q[0], q[1], q[2], q[3]),
              Vector3(t[0], t[1], t[2]),
            );
          }(),
          {
            for (final MapEntry(:key, :value)
                in ((x['resourceGroups'] as Map?) ?? const {}).entries)
              key as String: (value as num).toDouble(),
          },
          x['animTranslationScale'] == null
              ? null
              : () {
                  final a = d(x['animTranslationScale']);
                  return Vector3(a[0], a[1], a[2]);
                }(),
          x['mirror'] as int?,
        ),
    ]);
  }
}
