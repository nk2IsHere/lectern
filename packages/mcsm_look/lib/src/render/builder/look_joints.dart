part of 'look_passes.dart';

/// tt_skinned_body.glsl's JointInfo size: the slices' largest palette is 143
/// joints.
const _maxJoints = 192;

extension _TtJoints on LookPasses {
  /// A skinned draw's vertex stage (tt_skinned_body.glsl): its FrameInfo
  /// (an identity model matrix: the joints carry the placement) and its
  /// JointInfo block, a frame role per agent and palette, so the draw keeps
  /// while its joints move ([_TtJoints._skinnedJoints]).
  StageResources _skinnedResources(
    SceneAgent a,
    Vector3 scale,
    List<String> palette,
    List<Matrix4>? inverseBinds,
    MirroredCamera camera,
    Uint8List materialParams,
  ) {
    final joints = _skinnedJoints(a, scale, palette, inverseBinds);
    final info = Float32List(44)
      ..setAll(0, Matrix4.identity().storage)
      ..setAll(16, camera.transform.storage)
      ..[32] = camera.position.x
      ..[33] = camera.position.y
      ..[34] = camera.position.z
      ..[35] = 1;
    return StageResources(
      blocks: {
        'FrameInfo': info.buffer.asUint8List(),
        'MaterialParams': materialParams,
        'JointInfo': joints,
      },
    );
  }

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

  /// Writes [st]'s bytes for [a] from the agent's [JointTable] in place.
  /// Each palette joint is [world] × posed joint (root space) × the rig's
  /// inverse bind, mirrored into the shaders' frame (the look's joint nodes'
  /// `globalTransform × inverseBind`), 16 floats column by column. The bytes
  /// stay last frame's while the world and the joints are the same. A state
  /// with a range in the held layout of skin once's joint table writes into
  /// that range of the table's next buffer, any other state into the next of
  /// its own blocks.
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
    // A plan holds a block until the third plan after it, as the runner
    // keeps three frames in flight (FrameSlots' role rings). The table's
    // next buffer and the state's next block are free.
    final b = _skins;
    final ranged = skinOnce && st.layout == b.layout;
    final turn = ranged ? b.joints.aheadTurn : (st.turn + 1) % 3;
    final into = ranged
        ? st.tableFloats(b.joints.ahead(b.heldTexels * 16), turn, b.layout)
        : st.home(turn);
    // The state's last bytes, unless the next buffer holds them, which the
    // write below replaces.
    final kept = !identical(into, st.floats);
    // JointInfoMath writes a list of floats of its own, the buffer's or the
    // block's. AOT stores a float into a view through a call that boxes it.
    final out = ranged ? b.joints.floatsAt(turn) : into;
    final outAt = ranged ? st.rangeAt >> 2 : 0;
    JointInfoMath.write(out, outAt, st.joints, world, table, at, idx, st.binds);
    // Joints that moved to the same bytes under the same world keep last
    // frame's block.
    if (sameWorld && kept && LookPasses._sameBits(into, st.floats!)) {
      if (st.written != frame) _slots.markSteady(last);
      return;
    }
    st
      ..written = frame
      ..version += 1;
    if (ranged) {
      st
        ..bytes = st.tableBytes(turn)
        ..floats = into
        ..inTable = true;
      b.heldIn(turn, st);
    } else {
      st
        ..turn = turn
        ..bytes = st.homeBytes(turn)
        ..floats = into
        ..inTable = false;
    }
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

/// An agent palette's JointInfo bytes and what made them. The bytes are in a
/// range of skin once's joint table, or in one of three blocks of the
/// state's own in turn.
final class _JointState {
  _JointState(this.palette, this.makeBinds)
    : joints = palette.length,
      binds = JointInfoMath.bindFloats(makeBinds);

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

  final world = Float32List(16);

  /// The joint table, its agent's first float and its version of the last
  /// bytes, null for the identity's joints.
  Float32List? table;
  int tableAt = 0, tableVersion = -1;

  /// The current bytes and their floats, and whether they are in a buffer
  /// of skin once's joint table.
  Uint8List? bytes;
  Float32List? floats;
  bool inTable = false;

  /// The state's own block of [bytes] when they are not in the table.
  int turn = 0;

  /// The frame of the slots that last wrote [bytes].
  int written = -1;

  /// Counts the writes of [bytes].
  int version = 0;

  /// The layout of skin once's joint table that gave the state its range
  /// [range], at byte [rangeAt] of each buffer, −1 for none.
  int layout = -1, range = 0, rangeAt = 0;

  /// The palette's JointInfo role, named once.
  FrameRole? role;

  /// The blocks of 192 joints for draws that bind JointInfo themselves, three
  /// in turn once a draw binds it, and what made the current one.
  List<Uint8List>? paddedRing;
  Uint8List? padded;
  int paddedTurn = 0, paddedVersion = -1, paddedFrame = -1;

  List<Float32List>? _homes;
  List<Uint8List>? _homeBytes;
  // alloc: once per agent palette
  final _tableOf = List<Uint8List?>.filled(3, null);
  // alloc: once per agent palette
  final _tableFloats = List<Float32List?>.filled(3, null);
  // alloc: once per agent palette
  final _tableBytes = List<Uint8List?>.filled(3, null);
  final _tableLayout = Int32List(3)..fillRange(0, 3, -1);

  /// The state's own block [turn].
  Float32List home(int turn) => (_homes ?? _makeHomes())[turn];

  /// The bytes of the state's own block [turn].
  Uint8List homeBytes(int turn) {
    home(turn);
    return _homeBytes![turn];
  }

  // alloc-cold: once per agent palette that writes a block of its own
  List<Float32List> _makeHomes() {
    final homes = _homes = [
      for (var i = 0; i < 3; i++) Float32List(joints * 16),
    ];
    _homeBytes = [for (final h in homes) h.buffer.asUint8List()];
    return homes;
  }

  /// The state's range in [table], buffer [turn] of the joint table, under
  /// [layout].
  Float32List tableFloats(Uint8List table, int turn, int layout) =>
      identical(_tableOf[turn], table) && _tableLayout[turn] == layout
      ? _tableFloats[turn]!
      : _tableViews(table, turn, layout);

  /// The bytes of the range that [tableFloats] gave for [turn].
  Uint8List tableBytes(int turn) => _tableBytes[turn]!;

  // alloc-cold: a layout of the joint table made again, or a buffer grown
  Float32List _tableViews(Uint8List table, int turn, int layout) {
    _tableOf[turn] = table;
    _tableLayout[turn] = layout;
    final at = table.offsetInBytes + rangeAt;
    _tableBytes[turn] = table.buffer.asUint8List(at, joints * 64);
    return _tableFloats[turn] = table.buffer.asFloat32List(at, joints * 16);
  }

  /// Copies the bytes out of the joint table into the state's next block of
  /// its own, before the table's layout changes.
  void leaveTable() {
    if (!inTable) return;
    turn = (turn + 1) % 3;
    final into = homeBytes(turn)..setRange(0, joints * 64, bytes!);
    bytes = into;
    floats = _homes![turn];
    inTable = false;
  }

  // alloc-cold: once per agent palette that a draw binds itself
  static List<Uint8List> _paddedBlocks() => [
    Uint8List(_maxJoints * 64),
    Uint8List(_maxJoints * 64),
    Uint8List(_maxJoints * 64),
  ];
}
