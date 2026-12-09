part of 'look_passes.dart';

/// tt_skinned_body.glsl's JointInfo size: the slices' largest palette is 143
/// joints.
const _maxJoints = 192;

extension _TtJoints on LookPasses {
  /// [a]'s JointInfo for [palette] by its role. Skin once reads this frame's
  /// bytes from the frame's joint map, and the plan gets them only for a draw
  /// that binds the block ([_SkinOnceDraws._skinnedOnce]).
  Uint8List _skinnedJoints(
    SceneAgent a,
    List<String> palette,
    List<Matrix4>? inverseBinds,
  ) {
    // alloc: once per agent
    final byPalette = _jointStates[a.name] ??= HashMap.identity();
    // alloc: once per agent palette
    final st = byPalette[palette] ??= _JointState(palette.length);
    _jointBytes(st, a, a.joints?.call(palette), inverseBinds);
    // alloc: once per agent palette
    final role = st.role ??= FrameRole(
      // alloc: once per agent palette
      'S1 JointInfo ${a.name} ${_paletteIds[palette] ??= _paletteIds.length}',
    );
    _jointRoles[role.block] = st;
    return role.block;
  }

  /// Writes [st]'s bytes for [a]: per joint of the palette its world × posed
  /// joint (root space) × the rig's inverse bind, mirrored into the shaders'
  /// frame (the look's joint nodes' `globalTransform × inverseBind`), 16
  /// floats column by column. The bytes stay last frame's while the agent's
  /// world, joint rows and binds are the same.
  void _jointBytes(
    _JointState st,
    SceneAgent a,
    Float32List? rows,
    List<Matrix4>? inverseBinds,
  ) {
    final last = st.bytes;
    if (last != null &&
        identical(st.binds, inverseBinds) &&
        LookPasses._sameBits(st.world, a.world) &&
        (rows == null
            ? st.rows == null
            : st.rows != null && LookPasses._sameBits(st.rows!, rows))) {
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
    _TtJointMath.write(
      st.ring[st.turn],
      st.joints,
      a.world,
      rows,
      inverseBinds,
    );
    st.world.setAll(0, a.world);
    if (rows == null) {
      st.rows = null;
    } else {
      final kept = st.rows;
      if (kept == null || kept.length != rows.length) {
        // alloc: once per agent palette and joint count
        st.rows = Float32List.fromList(rows);
      } else {
        kept.setAll(0, rows);
      }
    }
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
    st.paddedVersion = st.version;
    return st.padded = into;
  }
}

/// The JointInfo floats of one palette from the agent's world, its joint rows
/// and the rig's inverse binds.
abstract final class _TtJointMath {
  static final _wp = Float32List(16);
  static final _joint = Float32List(16);

  /// Writes [joints] joints into [out], 16 floats each: `w · posed · bind`
  /// as two Matrix4 products, each rounded to floats as Matrix4's storage
  /// keeps them, then row 2 and column 2 negated (MirroredCamera.mirrored).
  /// A missing row is the identity, as is a missing bind.
  static void write(
    Float32List out,
    int joints,
    Float32List w,
    Float32List? rows,
    List<Matrix4>? inverseBinds,
  ) {
    final wp = _wp, j = _joint;
    final binds = inverseBinds?.length ?? 0;
    for (var k = 0; k < joints; k++) {
      // w · posed: posed's rows 0–2 from the row block, row 3 (0, 0, 0, 1).
      for (var c = 0; c < 4; c++) {
        final double p0, p1, p2;
        if (rows == null) {
          p0 = c == 0 ? 1.0 : 0.0;
          p1 = c == 1 ? 1.0 : 0.0;
          p2 = c == 2 ? 1.0 : 0.0;
        } else {
          p0 = rows[k * 12 + c];
          p1 = rows[k * 12 + 4 + c];
          p2 = rows[k * 12 + 8 + c];
        }
        final p3 = c == 3 ? 1.0 : 0.0;
        for (var r = 0; r < 4; r++) {
          wp[c * 4 + r] =
              w[r] * p0 + w[4 + r] * p1 + w[8 + r] * p2 + w[12 + r] * p3;
        }
      }
      final b = k < binds ? inverseBinds![k].storage : _identity;
      for (var c = 0; c < 4; c++) {
        final n0 = b[c * 4], n1 = b[c * 4 + 1];
        final n2 = b[c * 4 + 2], n3 = b[c * 4 + 3];
        for (var r = 0; r < 4; r++) {
          j[c * 4 + r] =
              wp[r] * n0 + wp[4 + r] * n1 + wp[8 + r] * n2 + wp[12 + r] * n3;
        }
      }
      final o = k * 16;
      for (var i = 0; i < 16; i++) {
        final r = i & 3, c = i >> 2;
        out[o + i] = (r == 2) != (c == 2) ? -1.0 * j[i] : j[i];
      }
    }
  }

  static final _identity = Matrix4.identity().storage;
}

/// An agent palette's JointInfo blocks, three in turn, and what made the
/// current one.
final class _JointState {
  _JointState(this.joints)
    // alloc: once per agent palette, the blocks of its ring
    : ring = [
        Float32List(joints * 16),
        Float32List(joints * 16),
        Float32List(joints * 16),
      ];

  /// The palette's joints.
  final int joints;

  final List<Float32List> ring;
  late final views = [for (final r in ring) r.buffer.asUint8List()];
  final world = Float32List(16);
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
