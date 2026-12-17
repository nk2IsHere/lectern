part of 'runtime_frame_source.dart';

/// One agent's joints as of the runtime's time [at] ([_skin]): its joint
/// poser (World.jointPoser), its posed chain products by joint index
/// (World.jointLocal's prefixes: an agent's joints share their chains), and
/// per joint of its skeleton the rows of posed · rest⁻¹ (made in [frame]
/// when its stamp is [frame]) and its rest inverse, read once.
final class _AgentSkin {
  _AgentSkin(this.agent);

  /// The agent whose joints these are, as [RuntimeFrameSource._skins] has
  /// its name.
  final String agent;

  /// NaN until the first frame (a nullable double boxed each write; perf).
  double at = double.nan;
  int frame = 0;
  JointPoser? poser;
  final prefixes = JointPrefixes();
  Object? skeleton;
  String? skeletonName;
  final indices = HashMap<List<String>, Int32List>.identity();
  Float32List table = Float32List(0);
  Int32List tableBits = Int32List(0);
  Int32List stamps = Int32List(0);
  List<Matrix4?> rests = const [];
  Uint8List restRead = Uint8List(0);

  /// Per joint of its skeleton its matrix in the agent's root space, 16
  /// floats ([JointPoser.globalInto]), made in [frame] when its stamp is
  /// [frame].
  Object? posedSkeleton;
  final posedIndices = HashMap<List<String>, Int32List>.identity();
  Float32List posed = Float32List(0);
  Int32List posedStamps = Int32List(0);

  /// The packed pose that [frame]'s rows were made from: its skeleton, its
  /// joint names and a copy of its floats.
  Object? poseSkeleton;
  PoseKeys? poseKeys;
  Float32List pose = _noPose;
  int poseFloats = -1;

  /// Whether [p], the packed pose of [poser], holds the pose that [frame]'s
  /// rows were made from, bit for bit; else keeps a copy of it.
  bool samePose(JointPoser poser, PackedPose p) {
    final n = p.floats, d = p.data;
    var same =
        n == poseFloats &&
        identical(poser.skeleton, poseSkeleton) &&
        identical(p.poseKeys, poseKeys);
    for (var i = 0; same && i < n; i++) {
      final x = d[i], y = pose[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return true;
    // alloc: a pose larger than the copy
    if (pose.length < n) pose = Float32List(n);
    pose.setRange(0, n, d);
    poseFloats = n;
    poseSkeleton = poser.skeleton;
    poseKeys = p.poseKeys;
    return false;
  }

  /// [samePose] of [p], a pose of the sim store's bound slot, read where it
  /// is in the slot's pool.
  bool sameStorePose(JointPoser poser, StorePose p) {
    final n = p.floats, d = p.data, o = p.offset;
    var same =
        n == poseFloats &&
        identical(poser.skeleton, poseSkeleton) &&
        identical(p.poseKeys, poseKeys);
    for (var i = 0; same && i < n; i++) {
      final x = d[o + i], y = pose[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return true;
    // alloc: a pose larger than the copy
    if (pose.length < n) pose = Float32List(n);
    pose.setRange(0, n, d, o);
    poseFloats = n;
    poseSkeleton = poser.skeleton;
    poseKeys = p.poseKeys;
    return false;
  }

  /// Forgets the pose: the next frame's rows are made anew.
  void forgetPose() => poseFloats = -1;

  /// Each palette's rows as last given ([RuntimeFrameSource._skin], and
  /// [RuntimeFrameSource._joints]'s): a frame's meshes and passes ask for
  /// the same palette several times, and a still agent's rows hold from
  /// frame to frame.
  final skinRows = HashMap<List<String>, _KeptRows>.identity();
  final jointRows = HashMap<List<String>, _KeptRows>.identity();

  /// Set while the rows of [at] are its entity's runs of the build's joint
  /// rows ([BuildJoints]), which the joint system made from the sim store's
  /// pose over [storeSkeleton]. The joints are 16 floats a joint from
  /// [storeJointsAt] and the skin rows 12 floats a joint from
  /// [storeRowsAt].
  bool store = false;
  SkeletonData? storeSkeleton;
  Float32List storeJoints = _noPose, storeRows = _noPose;
  int storeJointsAt = 0, storeRowsAt = 0;

  /// Set once a reader asked for skin rows, and while the runs hold them.
  bool skin = false, skinMade = false;

  /// The store's attaches, the entity, its pose version, its bind and the
  /// rows table that the runs were last read under.
  int storeOf = -1, entity = -1, poseAt = -1, bind = -1, rowsOf = -1;

  /// Each palette's joint indices in [storeSkeleton], found once.
  // alloc: once per agent's joint state
  final storeIndices = HashMap<List<String>, Int32List>.identity();

  /// The entity's skin rows and joints, copied once per [frame] into lists
  /// of the agent's own, which the readers read. A reader's loop must meet
  /// one kind of float list. AOT reads a list that can be of several kinds
  /// through a call that boxes each float.
  Float32List _skinCopy = _noPose, _jointsCopy = _noPose;
  int _skinCopied = -1, _jointsCopied = -1;

  /// The skin rows that [SkinTable.rows] gives, the store's runs or [table].
  Float32List get skinTable => store ? _ownSkin() : table;

  Float32List _ownSkin() {
    if (_skinCopied == frame) return _skinCopy;
    final n = (storeSkeleton?.joints.length ?? 0) * 12;
    // alloc: an agent's first rows, or rows of a longer skeleton
    if (_skinCopy.length < n) _skinCopy = Float32List(n);
    // A typed list's range copies its bytes, bit for bit.
    _skinCopy.setRange(0, n, storeRows, storeRowsAt);
    _skinCopied = frame;
    return _skinCopy;
  }

  /// The entity's joints, 16 floats a joint from 0.
  Float32List ownJoints() {
    if (_jointsCopied == frame) return _jointsCopy;
    final n = (storeSkeleton?.joints.length ?? 0) * 16;
    // alloc: an agent's first joints, or joints of a longer skeleton
    if (_jointsCopy.length < n) _jointsCopy = Float32List(n);
    _jointsCopy.setRange(0, n, storeJoints, storeJointsAt);
    _jointsCopied = frame;
    return _jointsCopy;
  }

  // alloc-cold: a skeleton change
  /// Starts the skinning table over for [poser]'s skeleton [name].
  void tableFor(JointPoser poser, String name) {
    final n = poser.jointCount;
    skeleton = poser.skeleton;
    skeletonName = name;
    indices.clear();
    table = Float32List(n * 12);
    tableBits = Int32List.view(table.buffer);
    stamps = Int32List(n);
    rests = List.filled(n, null);
    restRead = Uint8List(n);
  }

  // alloc-cold: a skeleton change
  /// Starts the posed table over for [poser]'s skeleton.
  void posedFor(JointPoser poser) {
    final n = poser.jointCount;
    posedSkeleton = poser.skeleton;
    posedIndices.clear();
    posed = Float32List(n * 16);
    posedStamps = Int32List(n);
  }
}

final _noPose = Float32List(0);

/// The binds of the posed skeletons and the joint rows of the sim store's
/// entities, one of each for the frame sources over one runtime.
final class _SharedJoints {
  // alloc-cold: once per runtime
  _SharedJoints() {
    _finalizer.attach(this, _memory, detach: this);
  }

  /// The joint rows, made at the first read of a store.
  BuildJoints get build => _build ??= _newBuild();
  BuildJoints? _build;

  // alloc-cold: once per runtime
  BuildJoints _newBuild() =>
      _memory.build = BuildJoints(JointBinds(), workers: jointWorkers);

  final _memory = _JointMemory();
  static final _finalizer = Finalizer<_JointMemory>((m) => m.free());

  static final _ofRuntime = Expando<_SharedJoints>('joint rows');

  // alloc-cold: once per frame source
  static _SharedJoints of(Object runtime) =>
      _ofRuntime[runtime] ??= _SharedJoints();
}

/// The native memory of a [_SharedJoints], which its finalizer frees.
final class _JointMemory {
  BuildJoints? build;

  void free() {
    final b = build;
    if (b != null) unawaited(b.close());
  }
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
    rowsFill[next] = ++_fills;
    _spare = rows;
    return rows = next;
  }

  /// The list that the next rows of [floats] floats are written into in
  /// place, given to [takeSpare] after.
  Float32List spare(int floats) {
    // alloc: a palette's first rows, or rows of another length
    if (_spare.length != floats) _spare = Float32List(floats);
    return _spare;
  }

  /// [take] of the rows that [spare] holds.
  Float32List takeSpare(int frame) {
    this.frame = frame;
    final made = _spare;
    var same = rows.length == made.length;
    for (var i = 0; same && i < made.length; i++) {
      final x = rows[i], y = made[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return rows;
    rowsFill[made] = ++_fills;
    _spare = rows;
    return rows = made;
  }

  /// The fills given so far, over all kept rows ([rowsFill]).
  static int _fills = 0;
}

/// The frame source's scratch rows by joint count and its palette lists
/// by joints.
final class _RowTables {
  final _scratch = <Float32List?>[];

  /// The bits of each [scratch] list, by joint count.
  // alloc: once per frame source
  final bits = <Int32List?>[];

  /// Each palette list's [_FrameSkins._samePalette].
  final paletteOf = HashMap<List<String>, List<String>>.identity();
  final _byJoints = HashMap<List<String>, List<String>>(
    equals: RuntimeFrameSource._sameStems,
    hashCode: Object.hashAll,
  );

  /// A palette's rows while they are made, by joint count. Each joint's rows
  /// are written whole.
  Float32List scratch(int joints) =>
      (joints < _scratch.length ? _scratch[joints] : null) ??
      _newScratch(joints);

  // alloc-cold: a palette length first seen
  Float32List _newScratch(int joints) {
    if (joints >= _scratch.length) {
      _scratch.length = joints + 1;
      bits.length = joints + 1;
    }
    final made = Float32List(joints * 12);
    bits[joints] = Int32List.view(made.buffer);
    return _scratch[joints] = made;
  }

  // alloc-cold: a palette list seen for the first time
  List<String> newPalette(List<String> palette) =>
      paletteOf[palette] = _byJoints[palette] ??= palette;

  // alloc-cold: once per scene close
  void forgetPalettes() {
    paletteOf.clear();
    _byJoints.clear();
  }
}

/// What an agent's keys give its frame values, as of its keys' version:
/// its meshes (and the mesh keys' values they were read from), visibility,
/// camera facing and the agent it shares a skeleton with.
final class _Keyed {
  bool read = false;
  int version = 0;

  /// The set, the marks and the tick of the keys' last read.
  Object? set;
  KeyMarks? marks;
  int tick = 0;
  Object? listKey, oneKey;
  List<String>? meshes;
  bool visible = true, facing = false;
  String? share;

  /// The store's attaches, the entity and the store frame of the last read
  /// from the sim store ([RuntimeFrameSource._storeKeys]), -1 for a read of
  /// the replica's keys.
  int storeOf = -1, storeEntity = -1, storeAt = 0;

  /// The agent that [share] named for [shareFor] and its skeleton, found
  /// under the slice's agent epoch and snapshot reads [shareEpoch] and
  /// [shareReads].
  String? shareOf, sharePosed, shareSkeleton;
  Object? shareFor;
  int shareEpoch = -1, shareReads = -1;
}

/// Whether none of the keys that [_update] reads was marked after [tick].
bool _keyedHold(KeyMarks marks, int tick) {
  for (var i = 0; i < _keyedIds.length; i++) {
    if (marks.markOf(_keyedIds[i]) > tick) return false;
  }
  return true;
}

final _keyedIds = [
  for (final k in [
    'D3D Mesh List',
    'D3D Mesh',
    'Runtime: Visible',
    'Camera Facing',
    'Render Share Skeleton With Agent',
  ])
    PropKeys.named(k),
];

/// The frame source's skinning and joint rows (with its tables).
extension _FrameSkins on RuntimeFrameSource {
  /// Per palette joint the rows of posed · rest⁻¹, both in the agent's root
  /// space (World.jointLocal; the mesh is bound in its skeleton's rest
  /// pose); identity rows for a joint the skeleton lacks.
  Float32List _skin(String agent, String skeleton, List<String> palette) {
    final s = _skinOf(agent)..skin = true;
    _skinNow(s);
    _storeSkin(s);
    final same = _samePalette(palette);
    final kept = s.skinRows[same] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(
      s.frame,
      _skinInto(agent, skeleton, same, _rows.scratch(same.length)),
    );
  }

  /// [_skin]'s rows written into [out], a scratch of [_RowTables.scratch].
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
    if (s.store) return _storeSkinInto(s, palette, out);
    final poser = s.poser;
    if (poser == null) {
      for (var k = 0; k < palette.length; k++) {
        _identityRows(out, k);
      }
      return out;
    }
    if (!identical(s.skeleton, poser.skeleton) || s.skeletonName != skeleton) {
      s.tableFor(poser, skeleton);
    }
    // Each palette's joint indices, found once (its names may be Symbols).
    final idx = s.indices[palette] ??= Int32List.fromList([
      for (final j in palette) poser.indexOf(j) ?? -1,
    ]);
    final stamps = s.stamps;
    for (var k = 0; k < idx.length; k++) {
      final i = idx[k];
      if (i < 0) {
        _identityRows(out, k);
        continue;
      }
      if (stamps[i] != s.frame) _skinRow(s, poser, palette[k], i);
      _copyRows(out, k, s.tableBits, i);
    }
    return out;
  }

  /// Makes the rows of posed · rest⁻¹ of joint [i], named [joint], in [s]'s
  /// table for its frame.
  void _skinRow(_AgentSkin s, JointPoser poser, String joint, int i) {
    s.stamps[i] = s.frame;
    if (s.restRead[i] == 0) {
      s.restRead[i] = 1;
      s.rests[i] = switch (runtime.world.jointLocal(
        s.agent,
        joint,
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
    final e = m.storage, table = s.table;
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 4; c++) {
        table[i * 12 + r * 4 + c] = e[c * 4 + r];
      }
    }
  }

  /// Makes the rows of [palette]'s joints in [l]'s table for this frame, as
  /// [_skin] makes them before its copy. Returns the places of the joints in
  /// the table, −1 for a joint that the skeleton lacks, or null for an agent
  /// without a pose.
  Int32List? _posePalette(_LiveAgent l, List<String> palette) {
    _poseVersionOf(l);
    final s = l._poseSkin! as _AgentSkin;
    s.skin = true;
    if (s.store) {
      _storeSkin(s);
      return s.storeIndices[palette] ??= _storeIndicesOf(
        s.storeSkeleton!,
        palette,
      );
    }
    final poser = s.poser;
    if (poser == null) return null;
    final skeleton = l._skeleton!;
    if (!identical(s.skeleton, poser.skeleton) || s.skeletonName != skeleton) {
      s.tableFor(poser, skeleton);
    }
    final idx = s.indices[palette] ??= _indicesOf(poser, palette);
    final stamps = s.stamps;
    for (var k = 0; k < idx.length; k++) {
      final i = idx[k];
      if (i >= 0 && stamps[i] != s.frame) _skinRow(s, poser, palette[k], i);
    }
    return idx;
  }

  // alloc-cold: a palette's first rows for a skeleton
  static Int32List _indicesOf(JointPoser poser, List<String> palette) =>
      Int32List.fromList([for (final j in palette) poser.indexOf(j) ?? -1]);

  // alloc-cold: a palette's first rows for a skeleton
  static Int32List _storeIndicesOf(SkeletonData sk, List<String> palette) =>
      Int32List.fromList([
        for (final j in palette) JointPoser.indexIn(sk, j) ?? -1,
      ]);

  /// [agent]'s joint state for the runtime's time: a new frame (the world
  /// moved) takes a fresh poser and drops the chain products. The same
  /// poser over a packed pose that holds the last frame's floats keeps the
  /// frame, and with it the rows made in it.
  _AgentSkin _skinAt(String agent) => _skinNow(_skinOf(agent));

  /// [agent]'s joint state, made at its first use.
  _AgentSkin _skinOf(String agent) => _skins[agent] ??= _AgentSkin(agent);

  /// [s] as of the runtime's time ([_skinAt]). A frame source over a
  /// replica that reads the sim's store reads the rows of the agent's
  /// entity there. Runs that a rows table made again moved are read again
  /// at once.
  _AgentSkin _skinNow(_AgentSkin s) {
    final time = runtime.time;
    final store = _store;
    if (s.at != time ||
        (s.store && s.rowsOf != _jointState.build.rowsGeneration)) {
      s.at = time;
      if (store != null && _storeRows(s, store)) return s;
      if (s.store) {
        // The rows of the world's poser are made again.
        s
          ..store = false
          ..entity = -1
          ..forgetPose();
      }
      final poser = runtime.world.jointPoser(s.agent);
      final pose = poser?.pose;
      if (poser != null && pose is PackedPose) {
        if (s.samePose(poser, pose) && identical(poser, s.poser)) return s;
      } else if (poser != null && pose is StorePose) {
        if (s.sameStorePose(poser, pose) && identical(poser, s.poser)) {
          return s;
        }
      } else {
        s.forgetPose();
      }
      s
        ..frame += 1
        ..prefixes.clear()
        ..poser = poser;
    }
    return s;
  }

  /// Reads [s]'s rows from its entity's runs of the build's joint rows.
  /// Returns false when the agent has no skeleton, its name has no live
  /// entity in the bound slot or its pose there is not over a skeleton of
  /// the store.
  bool _storeRows(_AgentSkin s, SimStoreReader store) {
    final slice = runtime.slice;
    final stem = slice.agent(s.agent)?.skeleton;
    final sk = stem == null ? null : slice.skeleton(stem);
    if (sk == null) return false;
    final j = _jointState.build..update(store);
    final id = store.liveIdOfKey(_slice.agentKey(s.agent));
    if (id < 0 || !j.rowsOf(id, sk, s.skin)) return false;
    final v = j.rows, version = store.tables!.pose.version(id);
    if (!s.store ||
        version != s.poseAt ||
        id != s.entity ||
        store.attaches != s.storeOf ||
        v.bind[id] != s.bind ||
        j.rowsGeneration != s.rowsOf) {
      s
        ..frame += 1
        ..poseAt = version
        ..entity = id
        ..storeOf = store.attaches
        ..bind = v.bind[id]
        ..rowsOf = j.rowsGeneration;
    }
    if (!identical(sk, s.storeSkeleton)) {
      s
        ..storeSkeleton = sk
        ..storeIndices.clear();
    }
    s
      ..store = true
      ..poser = null
      ..skinMade = s.skin;
    _storeRuns(s, v, id);
    return true;
  }

  /// Points [s] to entity [id]'s runs of [v].
  static void _storeRuns(_AgentSkin s, JointRowViews v, int id) {
    s
      ..storeJoints = v.joints
      ..storeJointsAt = v.jointsAt[id]
      ..storeRows = v.rows
      ..storeRowsAt = v.rowsAt[id];
  }

  /// Makes the skin rows of [s]'s entity where its runs do not hold them.
  void _storeSkin(_AgentSkin s) {
    if (!s.store || s.skinMade) return;
    final j = _jointState.build;
    if (j.rowsOf(s.entity, s.storeSkeleton!, true)) {
      _storeRuns(s, j.rows, s.entity);
    }
    s
      ..skinMade = true
      .._skinCopied = -1;
  }

  /// [_skinInto]'s rows of [s]'s entity runs written into [out].
  Float32List _storeSkinInto(
    _AgentSkin s,
    List<String> palette,
    Float32List out,
  ) {
    final idx = s.storeIndices[palette] ??= _storeIndicesOf(
      s.storeSkeleton!,
      palette,
    );
    final rows = s.storeRows, at = s.storeRowsAt;
    for (var k = 0; k < idx.length; k++) {
      final i = idx[k];
      if (i < 0) {
        _identityRows(out, k);
        continue;
      }
      // A typed list's range copies its bytes, bit for bit.
      out.setRange(k * 12, k * 12 + 12, rows, at + i * 12);
    }
    return out;
  }

  /// Returns [l]'s [SceneAgent.poseVersion], a new one when its bones
  /// function, the joint state of the agent that poses it or that state's
  /// frame changed.
  int _poseVersionOf(_LiveAgent l) {
    if (l._poseAt >= l._changedAt) return l._poseVersion;
    l._poseAt = _stamp;
    final bones = l._bones, posed = l._posed;
    final _AgentSkin? s;
    if (bones == null || posed == null) {
      s = null;
    } else if (l._poseSkin case final _AgentSkin had
        when l._skinGen == _skinGen && identical(had.agent, posed)) {
      s = _skinNow(had);
    } else {
      s = _skinAt(posed);
      l._skinGen = _skinGen;
    }
    final frame = s?.frame ?? -1;
    if (!identical(bones, l._poseBones) ||
        !identical(s, l._poseSkin) ||
        frame != l._poseFrame ||
        l._poseVersion < 0) {
      l
        .._poseBones = bones
        .._poseSkin = s
        .._poseFrame = frame
        .._poseVersion = ++_versions;
    }
    return l._poseVersion;
  }

  /// [palette]'s posed joints in [agent]'s root space, three rows a joint
  /// (identity for a joint the skeleton lacks): [_skin] without the rest
  /// inverse, for meshes bound by their own inverse bind matrices. Each
  /// joint's rows are made once a frame and shared by the agent's meshes,
  /// as [_skin]'s are.
  Float32List _joints(String agent, List<String> palette) {
    final s = _skinAt(agent);
    final same = _samePalette(palette);
    final kept = s.jointRows[same] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    _jointsInto(s, same, kept.spare(same.length * 12));
    return kept.takeSpare(s.frame);
  }

  /// The one list of [palette]'s joints that the agents' tables are kept
  /// by. The meshes of one skin each bring a list of their own.
  List<String> _samePalette(List<String> palette) =>
      _rows.paletteOf[palette] ?? _rows.newPalette(palette);

  /// [_joints]' rows of [s]'s agent written into [out], each joint's rows
  /// from its matrix in [s]'s posed table.
  void _jointsInto(_AgentSkin s, List<String> palette, Float32List out) {
    if (s.store) {
      _storeJointsInto(s, palette, out);
      return;
    }
    final poser = s.poser;
    if (poser != null && !identical(s.posedSkeleton, poser.skeleton)) {
      s.posedFor(poser);
    }
    final idx = poser == null
        ? null
        : s.posedIndices[palette] ??= Int32List.fromList([
            for (final j in palette) poser.indexOf(j) ?? -1,
          ]);
    final table = s.posed, stamps = s.posedStamps, frame = s.frame;
    for (var k = 0; k < palette.length; k++) {
      final i = idx?[k] ?? -1;
      if (i < 0) {
        _identityRows(out, k);
        continue;
      }
      poser!.globalInto(i, table, stamps, frame);
      // The matrix's first three rows, column by column in the table.
      final o = k * 12, at = i * 16;
      out[o] = table[at];
      out[o + 1] = table[at + 4];
      out[o + 2] = table[at + 8];
      out[o + 3] = table[at + 12];
      out[o + 4] = table[at + 1];
      out[o + 5] = table[at + 5];
      out[o + 6] = table[at + 9];
      out[o + 7] = table[at + 13];
      out[o + 8] = table[at + 2];
      out[o + 9] = table[at + 6];
      out[o + 10] = table[at + 10];
      out[o + 11] = table[at + 14];
    }
  }

  /// [_jointsInto]'s rows of [s]'s entity runs, each joint's first three
  /// rows from its joint.
  void _storeJointsInto(_AgentSkin s, List<String> palette, Float32List out) {
    final idx = s.storeIndices[palette] ??= _storeIndicesOf(
      s.storeSkeleton!,
      palette,
    );
    final table = s.ownJoints(), base = 0;
    for (var k = 0; k < palette.length; k++) {
      final i = idx[k];
      if (i < 0) {
        _identityRows(out, k);
        continue;
      }
      // The matrix's first three rows, column by column in the table.
      final o = k * 12, at = base + i * 16;
      out[o] = table[at];
      out[o + 1] = table[at + 4];
      out[o + 2] = table[at + 8];
      out[o + 3] = table[at + 12];
      out[o + 4] = table[at + 1];
      out[o + 5] = table[at + 5];
      out[o + 6] = table[at + 9];
      out[o + 7] = table[at + 13];
      out[o + 8] = table[at + 2];
      out[o + 9] = table[at + 6];
      out[o + 10] = table[at + 10];
      out[o + 11] = table[at + 14];
    }
  }

  /// Writes the identity's three rows as joint [k] of [out].
  static void _identityRows(Float32List out, int k) {
    final o = k * 12;
    for (var c = 0; c < 12; c++) {
      out[o + c] = c == 0 || c == 5 || c == 10 ? 1.0 : 0.0;
    }
  }

  /// Copies joint [i]'s rows of a table's bits [from] as joint [k] of
  /// [out], bit for bit.
  void _copyRows(Float32List out, int k, Int32List from, int i) {
    final to = _rows.bits[out.length ~/ 12]!;
    for (var c = 0; c < 12; c++) {
      to[k * 12 + c] = from[i * 12 + c];
    }
  }
}

/// A joint's posed origin, for the renderer's own samples of an agent.
extension RuntimeFrameJoints on RuntimeFrameSource {
  /// [joint]'s (16 hex digits) posed origin in [agent]'s root space into
  /// [out]; false when the agent has no skeleton or its skeleton lacks the
  /// joint.
  bool jointOrigin(String agent, String joint, Float64List out) {
    final s = _skinAt(agent);
    if (s.store) {
      final i = JointPoser.indexIn(s.storeSkeleton!, joint);
      if (i == null) return false;
      final e = s.ownJoints(), at = i * 16;
      out
        ..[0] = e[at + 12]
        ..[1] = e[at + 13]
        ..[2] = e[at + 14];
      return true;
    }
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
