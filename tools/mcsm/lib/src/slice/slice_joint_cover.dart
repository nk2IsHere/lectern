part of 'slice_job.dart';

/// The joints that the animations of a boot move, each file read once.
class _JointCover {
  _JointCover(this.input);
  final VfsSliceInput input;

  /// The joint names that each animation can move, by lower-cased name,
  /// and the joints of each skeleton, null for a file that does not read.
  final _animJoints = <String, Set<int>?>{};
  final _skeletonJoints = <String, (Set<int>, int)?>{};

  /// Returns how many of [skl]'s joints [anm] moves and how many it has. A
  /// joint moves by a skeletal pose's bone (0 pads the bone lists), by S2's
  /// compressed tracks' bone or by a keyed transform with its name, matched
  /// by name as the exe binds an animation to an agent's skeleton at play
  /// time. Each file is read once.
  (int, int) cover(String anm, String skl) {
    final a = _animJoints.putIfAbsent(anm.toLowerCase(), () {
      try {
        final f = input.file(anm);
        if (f == null) return null;
        final anim = AnimationData.fromMeta(f);
        return {
          for (final v in anim.values) ...[
            for (final b in [...?v.skeletal?.bones, ...?v.tracks?.bones])
              if (b != 0) b,
            if (v.transformKeys != null) v.name,
          ],
        };
      } on TelltaleFormatError {
        return null;
      }
    });
    final k = _skeletonJoints.putIfAbsent(skl.toLowerCase(), () {
      try {
        final f = input.file(skl);
        if (f == null) return null;
        final sk = SkeletonInfo.fromMeta(f);
        return ({for (final j in sk.joints) j.name}, sk.joints.length);
      } on TelltaleFormatError {
        return null;
      }
    });
    if (a == null || k == null) return (0, 0);
    final (joints, count) = k;
    if (count == 0) return (0, 0);
    return (a.where(joints.contains).length, count);
  }
}
