part of 'look_passes.dart';

/// tt_skinned_body.glsl's JointInfo size: the slices' largest palette is 143
/// joints.
const _maxJoints = 192;

extension _TtJoints on LookPasses {
  /// [a]'s JointInfo for [palette] by its role, placed by its world times
  /// its render [scale] (formats/telltale/visual/shadows.md "Type 3"). Skin
  /// once reads this frame's bytes from the frame's joint map, and the plan
  /// gets them only for a draw that binds the block
  /// ([_SkinOnceDraws._skinnedOnce]). The palettes of an agent's meshes with
  /// the same joints and inverse binds share one block, written once a
  /// frame from the agent's [JointTable] in place.
  Uint8List _skinnedJoints(
    SceneAgent a,
    Vector3 scale,
    List<String> palette,
    List<Matrix4>? inverseBinds,
  ) {
    // The sets of one agent ask in a row. The last agent's map is found
    // again without a lookup by name.
    final name = a.name;
    final byPalette = identical(name, _jointAgent)
        ? _jointByPalette!
        // alloc: once per agent
        : _jointByPalette = _jointStates[name] ??= HashMap.identity();
    _jointAgent = name;
    final st =
        byPalette[palette] ?? _newJointState(byPalette, palette, inverseBinds);
    if (st.seen == _slots.frame && identical(st.seenAgent, a)) {
      return st.role!.block;
    }
    st
      ..seen = _slots.frame
      ..seenAgent = a;
    final world = _jointWorld..setAll(0, a.world);
    for (var i = 0; i < 4; i++) {
      world[i] *= scale.x;
      world[4 + i] *= scale.y;
      world[8 + i] *= scale.z;
    }
    _jointBytes(st, a, world);
    // alloc: once per agent palette
    final role = st.role ??= FrameRole(
      // alloc: once per agent palette
      'S1 JointInfo ${a.name} ${_paletteIds[st.palette] ??= _paletteIds.length}',
    );
    _jointRoles[role.block] = st;
    return role.block;
  }

  // alloc-cold: once per agent palette
  /// Returns the state for [palette] in [byPalette]. A palette with the
  /// joints and the inverse [binds] of another palette takes that one's
  /// state.
  _JointState _newJointState(
    HashMap<List<String>, _JointState> byPalette,
    List<String> palette,
    List<Matrix4>? binds,
  ) {
    for (final other in byPalette.values) {
      if (!_samePalette(other.palette, palette)) continue;
      if (identical(other.makeBinds, binds)) return byPalette[palette] = other;
    }
    return byPalette[palette] = _JointState(palette, binds);
  }

  static bool _samePalette(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Writes [st]'s bytes for [a]: per joint of the palette [world] × posed
  /// joint (root space) × the rig's inverse bind, mirrored into the shaders'
  /// frame (the look's joint nodes' `globalTransform × inverseBind`), 16
  /// floats column by column, from the agent's [JointTable] in place. The
  /// bytes stay last frame's while the world and the joints are the same.
  void _jointBytes(_JointState st, SceneAgent a, Float32List world) {
    final t = a.jointTable;
    final idx = t?.poseJoints(st.palette);
    // Without a pose every joint is the identity.
    final table = idx == null ? null : t!.joints;
    final at = idx == null ? 0 : t!.jointsAt;
    final version = idx == null ? -1 : t!.jointsVersion;
    final last = st.bytes, frame = _slots.frame;
    final sameWorld = last != null && LookPasses._sameBits(st.world, world);
    if (sameWorld &&
        identical(st.table, table) &&
        st.tableAt == at &&
        st.tableVersion == version) {
      // Last frame's bytes, unless this frame wrote them.
      if (st.written != frame) _slots.markSteady(last);
      return;
    }
    if (st.joints > _maxJoints) {
      throw StateError(
        '${a.name}: a palette of ${st.joints} joints '
        '(JointInfo holds $_maxJoints)',
      );
    }
    st
      ..table = table
      ..tableAt = at
      ..tableVersion = version;
    // The next block of the ring, written in place: a plan holds a block
    // until the third plan after it, as the runner keeps three frames in
    // flight (FrameSlots' role rings).
    final next = (st.turn + 1) % 3;
    final into = st.ring[next];
    JointInfoMath.write(into, st.joints, world, table, at, idx, st.binds);
    // Joints that moved to the same bytes under the same world keep last
    // frame's block.
    if (sameWorld && LookPasses._sameBits(into, st.ring[st.turn])) {
      if (st.written != frame) _slots.markSteady(last);
      return;
    }
    st
      ..turn = next
      ..written = frame
      ..version += 1
      ..bytes = st.views[next];
    st.world.setAll(0, world);
  }

  /// [st]'s bytes for a draw that binds JointInfo itself: the block of the
  /// skinned body's 192 joints, the palette's joints first and zeros after.
  Uint8List _paddedJoints(_JointState st) {
    final frame = _slots.frame;
    final had = st.padded;
    if (had != null && st.paddedFrame == frame) return had;
    st.paddedFrame = frame;
    if (had != null && st.paddedVersion == st.version) {
      _slots.markSteady(had);
      return had;
    }
    final ring = st.paddedRing ??= _JointState._paddedBlocks();
    st.paddedTurn = (st.paddedTurn + 1) % 3;
    final into = ring[st.paddedTurn];
    final from = st.bytes!;
    into.setRange(0, from.length, from);
    _slots.markRewritten(into);
    st.paddedVersion = st.version;
    return st.padded = into;
  }
}

/// An agent palette's JointInfo blocks, three in turn, and what made the
/// current one.
final class _JointState {
  _JointState(this.palette, this.makeBinds)
    : joints = palette.length,
      binds = JointInfoMath.bindFloats(makeBinds),
      // alloc: once per agent palette, the blocks of its ring
      ring = [
        Float32List(palette.length * 16),
        Float32List(palette.length * 16),
        Float32List(palette.length * 16),
      ];

  final List<String> palette;

  /// The palette's joints.
  final int joints;

  /// The inverse binds of the palettes that share the state, and their
  /// floats.
  final List<Matrix4>? makeBinds;
  final Float32List? binds;

  /// The frame of the slots and the agent that the state was last asked for.
  int seen = -1;
  SceneAgent? seenAgent;

  final List<Float32List> ring;
  late final views = [for (final r in ring) r.buffer.asUint8List()];
  final world = Float32List(16);

  /// The joint table, its agent's first float and its version that the
  /// bytes were last made from, null for the identity's joints.
  Float32List? table;
  int tableAt = 0, tableVersion = -1;
  Uint8List? bytes;
  int turn = 0;

  /// The frame of the slots that last wrote [bytes].
  int written = -1;

  /// Counts the writes of [bytes].
  int version = 0;

  /// The palette's JointInfo role, named once.
  FrameRole? role;

  /// The blocks of 192 joints for draws that bind JointInfo, three in turn
  /// once a draw binds it, and what made the current one.
  List<Uint8List>? paddedRing;
  Uint8List? padded;
  int paddedTurn = 0, paddedVersion = -1, paddedFrame = -1;

  // alloc-cold: once per agent palette that a draw binds itself
  static List<Uint8List> _paddedBlocks() => [
    Uint8List(_maxJoints * 64),
    Uint8List(_maxJoints * 64),
    Uint8List(_maxJoints * 64),
  ];
}
