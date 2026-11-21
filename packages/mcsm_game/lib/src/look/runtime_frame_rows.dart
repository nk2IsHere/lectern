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

/// The frame source's skinning and joint rows (with its tables).
extension _FrameSkins on RuntimeFrameSource {
  /// Per palette joint the rows of posed · rest⁻¹, both in the agent's root
  /// space (World.jointLocal; the mesh is bound in its skeleton's rest
  /// pose); identity rows for a joint the skeleton lacks.
  Float32List _skin(String agent, String skeleton, List<String> palette) {
    final s = _skinAt(agent);
    final kept = s.skinRows[palette] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(
      s.frame,
      _skinInto(agent, skeleton, palette, _rowsScratch(palette.length)),
    );
  }

  /// [_skin]'s rows written into [out] (zeros).
  Float32List _skinInto(
    String agent,
    String skeleton,
    List<String> palette,
    Float32List out,
  ) {
    // An agent's meshes share its joints: each joint's rows are made once a
    // frame (the world holds still while a frame is built), kept by joint
    // index in the agent's table, stamped with the frame they were made in.
    final s = _skinAt(agent);
    final poser = s.poser;
    if (poser == null) {
      for (var k = 0; k < palette.length; k++) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
      }
      return out;
    }
    if (!identical(s.skeleton, poser.skeleton) || s.skeletonName != skeleton) {
      final n = poser.jointCount;
      s
        ..skeleton = poser.skeleton
        ..skeletonName = skeleton
        ..indices.clear()
        ..table = Float32List(n * 12)
        ..stamps = Int32List(n)
        ..rests = List.filled(n, null)
        ..restRead = Uint8List(n);
    }
    // Each palette's joint indices, found once (its names may be Symbols).
    final idx = s.indices[palette] ??= Int32List.fromList([
      for (final j in palette) poser.indexOf(j) ?? -1,
    ]);
    final table = s.table, stamps = s.stamps;
    for (var k = 0; k < idx.length; k++) {
      final i = idx[k];
      if (i < 0) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
        continue;
      }
      if (stamps[i] != s.frame) {
        stamps[i] = s.frame;
        if (s.restRead[i] == 0) {
          s.restRead[i] = 1;
          s.rests[i] = switch (runtime.world.jointLocal(
            agent,
            palette[k],
            pose: const {},
          )) {
            final rest? => Matrix4.inverted(rest),
            null => null,
          };
        }
        final inverse = s.rests[i];
        // posed · rest⁻¹ in place (posed is the world's fresh matrix): the
        // product `*` makes, without its copy and argument dispatch.
        final m = inverse == null
            ? (_jointScratch..setIdentity())
            : (poser.localAt(i, prefixes: s.prefixes, into: _jointScratch)
                ..multiply(inverse));
        final e = m.storage;
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            table[i * 12 + r * 4 + c] = e[c * 4 + r];
          }
        }
      }
      out.setRange(k * 12, k * 12 + 12, table, i * 12);
    }
    return out;
  }

  /// [agent]'s joint state for the runtime's time: a new frame (the world
  /// moved) takes a fresh poser and drops the chain products.
  _AgentSkin _skinAt(String agent) {
    final s = _skins[agent] ??= _AgentSkin();
    final time = runtime.time;
    if (s.at != time) {
      s
        ..at = time
        ..frame += 1
        ..prefixes.clear()
        ..poser = runtime.world.jointPoser(agent);
    }
    return s;
  }

  /// [palette]'s posed joints in [agent]'s root space, three rows a joint
  /// (identity for a joint the skeleton lacks): [_skin] without the rest
  /// inverse, for meshes bound by their own inverse bind matrices. Each
  /// joint's rows are made once a frame and shared by the agent's meshes,
  /// as [_skin]'s are.
  Float32List _joints(String agent, List<String> palette) {
    final s = _skinAt(agent);
    final kept = s.jointRows[palette] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(
      s.frame,
      _jointsInto(agent, palette, _rowsScratch(palette.length)),
    );
  }

  /// [_joints]' rows written into [out] (zeros).
  Float32List _jointsInto(String agent, List<String> palette, Float32List out) {
    final s = _skinAt(agent);
    final poser = s.poser;
    if (poser != null && !identical(s.posedSkeleton, poser.skeleton)) {
      final n = poser.jointCount;
      s
        ..posedSkeleton = poser.skeleton
        ..posedIndices.clear()
        ..posed = Float32List(n * 12)
        ..posedStamps = Int32List(n);
    }
    final idx = poser == null
        ? null
        : s.posedIndices[palette] ??= Int32List.fromList([
            for (final j in palette) poser.indexOf(j) ?? -1,
          ]);
    for (var k = 0; k < palette.length; k++) {
      final i = idx?[k] ?? -1;
      if (i < 0) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
        continue;
      }
      final table = s.posed;
      if (s.posedStamps[i] != s.frame) {
        s.posedStamps[i] = s.frame;
        final e = poser!
            .localAt(i, prefixes: s.prefixes, into: _jointScratch)
            .storage;
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            table[i * 12 + r * 4 + c] = e[c * 4 + r];
          }
        }
      }
      out.setRange(k * 12, k * 12 + 12, table, i * 12);
    }
    return out;
  }
}

/// A joint's posed origin, for the renderer's own samples of an agent.
extension RuntimeFrameJoints on RuntimeFrameSource {
  /// [joint]'s (16 hex digits) posed origin in [agent]'s root space into
  /// [out]; false when the agent has no skeleton or its skeleton lacks the
  /// joint.
  bool jointOrigin(String agent, String joint, Float64List out) {
    final s = _skinAt(agent);
    final poser = s.poser;
    final i = poser?.indexOf(joint);
    if (poser == null || i == null) return false;
    final e = poser
        .localAt(i, prefixes: s.prefixes, into: _jointScratch)
        .storage;
    out
      ..[0] = e[12]
      ..[1] = e[13]
      ..[2] = e[14];
    return true;
  }
}
