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
  /// frame.
  Uint8List _skinnedJoints(
    SceneAgent a,
    Vector3 scale,
    List<String> palette,
    List<Matrix4>? inverseBinds,
  ) {
    // The sets of one agent ask in a row: the last agent's map is found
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
    _jointBytes(st, a, world, a.joints?.call(st.palette), st.makeBinds);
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
  /// state. A palette with its joints alone takes a new state in that one's
  /// group.
  _JointState _newJointState(
    HashMap<List<String>, _JointState> byPalette,
    List<String> palette,
    List<Matrix4>? binds,
  ) {
    _JointGroup? group;
    for (final other in byPalette.values) {
      if (!_samePalette(other.palette, palette)) continue;
      if (identical(other.makeBinds, binds)) return byPalette[palette] = other;
      group = other.group;
    }
    return byPalette[palette] = _JointState(
      palette,
      group ?? _JointGroup(),
      binds,
    );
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
  /// floats column by column. The bytes stay last frame's while the world,
  /// joint rows and binds are the same.
  void _jointBytes(
    _JointState st,
    SceneAgent a,
    Float32List world,
    Float32List? rows,
    List<Matrix4>? inverseBinds,
  ) {
    final last = st.bytes;
    // Rows with a fill number are the same rows as long as the number is;
    // rows without one are compared with their copy.
    final fill = rows == null ? null : rowsFill[rows];
    if (last != null &&
        identical(st.binds, inverseBinds) &&
        LookPasses._sameBits(st.world, world) &&
        (rows == null
            ? !st.hadRows
            : st.hadRows &&
                  (fill != null
                      ? fill == st.rowsFill
                      : st.rowsFill == null &&
                            LookPasses._sameBits(st.rows!, rows)))) {
      // Last frame's bytes, unless this frame wrote them.
      if (st.written != _slots.frame) _slots.markSteady(last);
      return;
    }
    if (st.joints > _maxJoints) {
      throw StateError(
        '${a.name}: a palette of ${st.joints} joints '
        '(JointInfo holds $_maxJoints)',
      );
    }
    // The next block of the ring, written in place: a plan holds a block
    // until the third plan after it, as the runner keeps three frames in
    // flight (FrameSlots' role rings).
    st.turn = (st.turn + 1) % 3;
    // A state of the group written this frame from the same rows, binds and
    // world holds these bytes.
    final g = st.group, frame = _slots.frame;
    final from = g.written;
    if (from != null &&
        g.frame == frame &&
        identical(g.rows, rows) &&
        identical(g.binds, inverseBinds) &&
        LookPasses._sameBits(from.world, world)) {
      st.ring[st.turn].setAll(0, from.ring[from.turn]);
    } else {
      _TtJointMath.write(
        st.ring[st.turn],
        st.joints,
        world,
        rows,
        inverseBinds,
      );
      g
        ..written = st
        ..frame = frame
        ..rows = rows
        ..binds = inverseBinds;
    }
    st.world.setAll(0, world);
    st.hadRows = rows != null;
    if (rows != null && fill == null) {
      final kept = st.rows;
      if (kept == null || kept.length != rows.length) {
        // alloc: once per agent palette and joint count
        st.rows = Float32List.fromList(rows);
      } else {
        kept.setAll(0, rows);
      }
    }
    st.rowsFill = fill;
    st.binds = inverseBinds;
    st.written = _slots.frame;
    st.version++;
    st.bytes = st.views[st.turn];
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

/// The JointInfo floats of one palette from the agent's world, its joint rows
/// and the rig's inverse binds.
abstract final class _TtJointMath {
  static final _wp = Float32List(16);

  /// Writes [joints] joints into [out], 16 floats each. Each is `w · posed ·
  /// bind` as two Matrix4 products, each rounded to floats as Matrix4's
  /// storage keeps them, then row 2 and column 2 negated
  /// (MirroredCamera.mirrored).
  /// A missing row is the identity, as is a missing bind.
  static void write(
    Float32List out,
    int joints,
    Float32List w,
    Float32List? rows,
    List<Matrix4>? inverseBinds,
  ) {
    // The world's entries in locals once, wRC at row R and column C.
    final w00 = w[0], w10 = w[1], w20 = w[2], w30 = w[3];
    final w01 = w[4], w11 = w[5], w21 = w[6], w31 = w[7];
    final w02 = w[8], w12 = w[9], w22 = w[10], w32 = w[11];
    final w03 = w[12], w13 = w[13], w23 = w[14], w33 = w[15];
    final wp = _wp;
    final binds = inverseBinds?.length ?? 0;
    for (var k = 0; k < joints; k++) {
      // The first three rows of posed, pRC at row R and column C. Its last
      // row is (0, 0, 0, 1).
      double p00 = 1.0,
          p01 = 0.0,
          p02 = 0.0,
          p03 = 0.0,
          p10 = 0.0,
          p11 = 1.0,
          p12 = 0.0,
          p13 = 0.0,
          p20 = 0.0,
          p21 = 0.0,
          p22 = 1.0,
          p23 = 0.0;
      if (rows != null) {
        final o = k * 12;
        p00 = rows[o + 0];
        p01 = rows[o + 1];
        p02 = rows[o + 2];
        p03 = rows[o + 3];
        p10 = rows[o + 4];
        p11 = rows[o + 5];
        p12 = rows[o + 6];
        p13 = rows[o + 7];
        p20 = rows[o + 8];
        p21 = rows[o + 9];
        p22 = rows[o + 10];
        p23 = rows[o + 11];
      }
      // w · posed, rounded to floats as Matrix4's storage keeps it.
      wp[0] = w00 * p00 + w01 * p10 + w02 * p20 + w03 * 0.0;
      wp[1] = w10 * p00 + w11 * p10 + w12 * p20 + w13 * 0.0;
      wp[2] = w20 * p00 + w21 * p10 + w22 * p20 + w23 * 0.0;
      wp[3] = w30 * p00 + w31 * p10 + w32 * p20 + w33 * 0.0;
      wp[4] = w00 * p01 + w01 * p11 + w02 * p21 + w03 * 0.0;
      wp[5] = w10 * p01 + w11 * p11 + w12 * p21 + w13 * 0.0;
      wp[6] = w20 * p01 + w21 * p11 + w22 * p21 + w23 * 0.0;
      wp[7] = w30 * p01 + w31 * p11 + w32 * p21 + w33 * 0.0;
      wp[8] = w00 * p02 + w01 * p12 + w02 * p22 + w03 * 0.0;
      wp[9] = w10 * p02 + w11 * p12 + w12 * p22 + w13 * 0.0;
      wp[10] = w20 * p02 + w21 * p12 + w22 * p22 + w23 * 0.0;
      wp[11] = w30 * p02 + w31 * p12 + w32 * p22 + w33 * 0.0;
      wp[12] = w00 * p03 + w01 * p13 + w02 * p23 + w03 * 1.0;
      wp[13] = w10 * p03 + w11 * p13 + w12 * p23 + w13 * 1.0;
      wp[14] = w20 * p03 + w21 * p13 + w22 * p23 + w23 * 1.0;
      wp[15] = w30 * p03 + w31 * p13 + w32 * p23 + w33 * 1.0;
      final q00 = wp[0], q10 = wp[1], q20 = wp[2], q30 = wp[3];
      final q01 = wp[4], q11 = wp[5], q21 = wp[6], q31 = wp[7];
      final q02 = wp[8], q12 = wp[9], q22 = wp[10], q32 = wp[11];
      final q03 = wp[12], q13 = wp[13], q23 = wp[14], q33 = wp[15];
      final b = k < binds ? inverseBinds![k].storage : _identity;
      final o = k * 16;
      // Times the bind, then row 2 and column 2 negated.
      final b00 = b[0], b10 = b[1], b20 = b[2], b30 = b[3];
      out[o + 0] = q00 * b00 + q01 * b10 + q02 * b20 + q03 * b30;
      out[o + 1] = q10 * b00 + q11 * b10 + q12 * b20 + q13 * b30;
      out[o + 2] = -1.0 * (q20 * b00 + q21 * b10 + q22 * b20 + q23 * b30);
      out[o + 3] = q30 * b00 + q31 * b10 + q32 * b20 + q33 * b30;
      final b01 = b[4], b11 = b[5], b21 = b[6], b31 = b[7];
      out[o + 4] = q00 * b01 + q01 * b11 + q02 * b21 + q03 * b31;
      out[o + 5] = q10 * b01 + q11 * b11 + q12 * b21 + q13 * b31;
      out[o + 6] = -1.0 * (q20 * b01 + q21 * b11 + q22 * b21 + q23 * b31);
      out[o + 7] = q30 * b01 + q31 * b11 + q32 * b21 + q33 * b31;
      final b02 = b[8], b12 = b[9], b22 = b[10], b32 = b[11];
      out[o + 8] = -1.0 * (q00 * b02 + q01 * b12 + q02 * b22 + q03 * b32);
      out[o + 9] = -1.0 * (q10 * b02 + q11 * b12 + q12 * b22 + q13 * b32);
      out[o + 10] = q20 * b02 + q21 * b12 + q22 * b22 + q23 * b32;
      out[o + 11] = -1.0 * (q30 * b02 + q31 * b12 + q32 * b22 + q33 * b32);
      final b03 = b[12], b13 = b[13], b23 = b[14], b33 = b[15];
      out[o + 12] = q00 * b03 + q01 * b13 + q02 * b23 + q03 * b33;
      out[o + 13] = q10 * b03 + q11 * b13 + q12 * b23 + q13 * b33;
      out[o + 14] = -1.0 * (q20 * b03 + q21 * b13 + q22 * b23 + q23 * b33);
      out[o + 15] = q30 * b03 + q31 * b13 + q32 * b23 + q33 * b33;
    }
  }

  static final _identity = Matrix4.identity().storage;
}

/// An agent palette's JointInfo blocks, three in turn, and what made the
/// current one.
final class _JointState {
  _JointState(this.palette, this.group, this.makeBinds)
    : joints = palette.length,
      // alloc: once per agent palette, the blocks of its ring
      ring = [
        Float32List(palette.length * 16),
        Float32List(palette.length * 16),
        Float32List(palette.length * 16),
      ];

  final List<String> palette;

  /// The palette's joints.
  final int joints;

  final _JointGroup group;

  /// The inverse binds of the palettes that share the state.
  final List<Matrix4>? makeBinds;

  /// The frame of the slots and the agent that the state was last asked for.
  int seen = -1;
  SceneAgent? seenAgent;

  final List<Float32List> ring;
  late final views = [for (final r in ring) r.buffer.asUint8List()];
  final world = Float32List(16);

  /// Whether the bytes were made from rows. Rows with a [rowsFill] keep
  /// their number, rows without one a copy in [rows].
  bool hadRows = false;
  int? rowsFill;
  Float32List? rows;
  List<Matrix4>? binds;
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

/// The JointInfo states of one agent whose palettes hold the same joints,
/// and the one that last computed its bytes, in the slots' [frame], from
/// the joint [rows] and [binds] given.
final class _JointGroup {
  _JointState? written;
  int frame = -1;
  Float32List? rows;
  List<Matrix4>? binds;
}
