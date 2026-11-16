part of 'runtime_frame_source.dart';

/// One agent's joints as of the runtime's time [at] ([_skin]): its joint
/// poser (World.jointPoser), its posed chain products by joint index
/// (World.jointLocal's prefixes: an agent's joints share their chains), and
/// per joint of its skeleton the rows of posed · rest⁻¹ (made in [frame]
/// when its stamp is [frame]) and its rest inverse, read once.
final class _AgentSkin {
  /// NaN until the first frame (a nullable double boxed each write; perf).
  double at = double.nan;
  int frame = 0;
  JointPoser? poser;
  final prefixes = JointPrefixes();
  Object? skeleton;
  String? skeletonName;
  final indices = HashMap<List<String>, Int32List>.identity();
  Float32List table = Float32List(0);
  Int32List stamps = Int32List(0);
  List<Matrix4?> rests = const [];
  Uint8List restRead = Uint8List(0);

  /// Per joint of its skeleton the posed rows alone ([RuntimeFrameSource
  /// ._joints]), made in [frame] when its stamp is [frame].
  Object? posedSkeleton;
  final posedIndices = HashMap<List<String>, Int32List>.identity();
  Float32List posed = Float32List(0);
  Int32List posedStamps = Int32List(0);

  /// Each palette's rows as last given ([RuntimeFrameSource._skin], and
  /// [RuntimeFrameSource._joints]'s): a frame's meshes and passes ask for
  /// the same palette several times, and a still agent's rows hold from
  /// frame to frame.
  final skinRows = HashMap<List<String>, _KeptRows>.identity();
  final jointRows = HashMap<List<String>, _KeptRows>.identity();
}

/// A palette's rows as last given, and the agent frame they are of: the
/// same list again while they hold bit for bit, else the other of two
/// lists refilled (perf: a list per changed palette a frame). Rows hold
/// until the second change after they were given: a reader keeping them
/// longer copies them (S1's JointInfo; the unbatched skinning).
final class _KeptRows {
  int frame = -1;
  Float32List rows = Float32List(0);
  Float32List _spare = Float32List(0);

  Float32List take(int frame, Float32List made) {
    this.frame = frame;
    var same = rows.length == made.length;
    for (var i = 0; same && i < made.length; i++) {
      final x = rows[i], y = made[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return rows;
    final next = _spare.length == made.length
        ? (_spare..setAll(0, made))
        : Float32List.fromList(made);
    _spare = rows;
    return rows = next;
  }
}

/// What an agent's keys give its frame values, as of its keys' version:
/// its meshes (and the mesh keys' values they were read from), visibility,
/// camera facing and the agent it shares a skeleton with.
final class _Keyed {
  bool read = false;
  int version = 0;
  Object? listKey, oneKey;
  List<String>? meshes;
  bool visible = true, facing = false;
  String? share;
}
