part of 'runtime_frame_source.dart';

/// One agent's joints as of the runtime's time [at], read by [_skinNow].
/// They are its skeleton and its joints and skin rows in its root space. They are its
/// entity's runs of the build's joint rows ([BuildJoints]) or runs of its
/// own that [JointKernel] made here.
final class _AgentSkin {
  _AgentSkin(this.agent);

  /// The agent whose joints these are, as [RuntimeFrameSource._skins] has
  /// its name.
  final String agent;

  /// NaN until the first frame (a nullable double boxed each write; perf).
  double at = double.nan;

  /// Moves with each change of the rows.
  int frame = 0;

  /// The agent's skeleton, null without one.
  SkeletonData? skeleton;

  /// The joints, 16 floats a joint from [jointsAt], and the skin rows, 12
  /// floats a joint from [rowsAt].
  Float32List joints = _noPose, rows = _noPose;
  int jointsAt = 0, rowsAt = 0;

  /// Set once a reader asked for skin rows, and while [rows] holds them.
  bool skin = false, skinMade = false;

  /// The pose object that the rows were last made from here, and whether
  /// its floats are compared with [pose] to find a change.
  Object? poseObject;
  bool compared = false;

  /// The store's attaches, the entity, its pose version, its bind and the
  /// rows table that the rows were last read under, -1 for rows made here.
  int storeOf = -1, entity = -1, poseAt = -1, bind = -1, rowsOf = -1;

  /// The bind and the runs of the rows made here.
  int ownBind = -1;
  Float32List ownJoints = _noPose, ownRows = _noPose;

  /// A pose's values by joint for a pose without floats of its own.
  Float32List flat = _noPose;

  /// Each palette's joint indices in [skeleton], found once.
  final indices = HashMap<List<String>, Int32List>.identity();

  /// The view of [rows] that [SkinTable.rows] gives, and what it was made
  /// of.
  Float32List skinView = _noPose;
  Object? skinViewOf;
  int skinViewAt = -1, skinViewLength = -1;

  /// The copy of the pose's floats that the rows were made from.
  Float32List pose = _noPose;
  int poseFloats = -1;

  /// Whether [n] floats of [d] from [o] hold the pose that the rows were
  /// made from, bit for bit. Otherwise keeps a copy of them.
  bool samePose(Float32List d, int o, int n) {
    var same = n == poseFloats;
    for (var i = 0; same && i < n; i++) {
      final x = d[o + i], y = pose[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return true;
    // alloc: a pose larger than the copy
    if (pose.length < n) pose = Float32List(n);
    pose.setRange(0, n, d, o);
    poseFloats = n;
    return false;
  }

  /// [rows] from [rowsAt] as a list of the skeleton's skin rows.
  Float32List get skinRows {
    final n = (skeleton?.joints.length ?? 0) * 12;
    if (identical(skinViewOf, rows) &&
        skinViewAt == rowsAt &&
        skinViewLength == n) {
      return skinView;
    }
    return _newSkinView(n);
  }

  // alloc-cold: rows that moved
  Float32List _newSkinView(int n) {
    skinViewOf = rows;
    skinViewAt = rowsAt;
    skinViewLength = n;
    return skinView = Float32List.sublistView(rows, rowsAt, rowsAt + n);
  }

  /// Each palette's rows as last given ([RuntimeFrameSource._skin], and
  /// [RuntimeFrameSource._joints]'s): a frame's meshes and passes ask for
  /// the same palette several times, and a still agent's rows hold from
  /// frame to frame.
  final skinRowsOf = HashMap<List<String>, _KeptRows>.identity();
  final jointRows = HashMap<List<String>, _KeptRows>.identity();
}

final _noPose = Float32List(0);

/// The binds of the posed skeletons, the kernel that makes an agent's rows
/// here and the joint rows of the sim store's entities, one of each for the
/// frame sources over one runtime.
final class _SharedJoints {
  // alloc-cold: once per runtime
  _SharedJoints() {
    _finalizer.attach(this, _memory, detach: this);
  }

  final binds = JointBinds();
  final kernel = JointKernel();

  /// The joint rows, made at the first read of a store.
  BuildJoints get build => _build ??= _newBuild();
  BuildJoints? _build;

  // alloc-cold: once per runtime
  BuildJoints _newBuild() =>
      _memory.build = BuildJoints(binds, workers: jointWorkers);

  late final _memory = _JointMemory(binds);
  static final _finalizer = Finalizer<_JointMemory>((m) => m.free());

  static final _ofRuntime = Expando<_SharedJoints>('joint rows');

  // alloc-cold: once per frame source
  static _SharedJoints of(Object runtime) =>
      _ofRuntime[runtime] ??= _SharedJoints();
}

/// The native memory of a [_SharedJoints], which its finalizer frees.
final class _JointMemory {
  _JointMemory(this.binds);
  final JointBinds binds;
  BuildJoints? build;

  void free() {
    final b = build;
    if (b != null) {
      unawaited(b.close());
    } else {
      binds.close();
    }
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
    if (joints >= _scratch.length) _scratch.length = joints + 1;
    return _scratch[joints] = Float32List(joints * 12);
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
  /// space, as the mesh is bound in its skeleton's rest pose. A joint that
  /// the skeleton lacks has the identity's rows.
  Float32List _skin(String agent, String skeleton, List<String> palette) {
    final s = _skins[agent] ??= _AgentSkin(agent);
    s.skin = true;
    _skinNow(s);
    final same = _samePalette(palette);
    final kept = s.skinRowsOf[same] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(s.frame, _skinInto(s, same, _rows.scratch(same.length)));
  }

  /// [_skin]'s rows of [s] written into [out], a scratch of
  /// [_RowTables.scratch].
  Float32List _skinInto(_AgentSkin s, List<String> palette, Float32List out) {
    final sk = s.skeleton;
    if (sk == null) {
      for (var k = 0; k < palette.length; k++) {
        _identityRows(out, k);
      }
      return out;
    }
    final idx = s.indices[palette] ??= _indicesOf(sk, palette);
    final rows = s.rows, at = s.rowsAt;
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

  /// The skin rows of [l]'s posing agent for this frame. Returns the joint
  /// index of each joint of [palette] in [SkinTable.rows], −1 for a joint
  /// that the skeleton lacks, or null for an agent without a skeleton.
  Int32List? _posePalette(_LiveAgent l, List<String> palette) {
    _poseVersionOf(l);
    final s = l._poseSkin! as _AgentSkin;
    s.skin = true;
    _skinNow(s);
    final sk = s.skeleton;
    if (sk == null) return null;
    return s.indices[palette] ??= _indicesOf(sk, palette);
  }

  // alloc-cold: a palette's first rows for a skeleton
  static Int32List _indicesOf(SkeletonData sk, List<String> palette) =>
      Int32List.fromList([
        for (final j in palette) JointPoser.indexIn(sk, j) ?? -1,
      ]);

  /// [agent]'s joint state for the runtime's time.
  _AgentSkin _skinAt(String agent) =>
      _skinNow(_skins[agent] ??= _AgentSkin(agent));

  /// [s] as of the runtime's time. A new time reads its rows again, and
  /// [_AgentSkin.frame] moves when they changed. Skin rows asked for after
  /// the rows of a time are made at once.
  _AgentSkin _skinNow(_AgentSkin s) {
    final time = runtime.time;
    if (s.at != time) {
      s.at = time;
      _poseRows(s, false);
    } else if (s.skin && !s.skinMade) {
      _poseRows(s, true);
    }
    return s;
  }

  /// Reads or makes [s]'s rows. [again] makes the skin rows of a pose whose
  /// rows were read at this time, which keeps [_AgentSkin.frame].
  void _poseRows(_AgentSkin s, bool again) {
    final slice = runtime.slice;
    final stem = slice.agent(s.agent)?.skeleton;
    final sk = stem == null ? null : slice.skeleton(stem);
    if (!identical(sk, s.skeleton)) {
      s
        ..skeleton = sk
        ..indices.clear();
    }
    if (sk == null) {
      s
        ..poseObject = null
        ..compared = false
        ..skinMade = s.skin;
      if (!again) s.frame++;
      return;
    }
    final store = _store;
    if (store != null && _storeRows(s, store, sk, again)) return;
    _ownRows(s, sk, again);
  }

  /// Reads [s]'s rows from its entity's runs of the build's joint rows.
  /// Returns false when its name has no live entity in the bound slot or
  /// its pose there is not over a skeleton of the store.
  bool _storeRows(
    _AgentSkin s,
    SimStoreReader store,
    SkeletonData sk,
    bool again,
  ) {
    final j = _jointState.build;
    j.update(store);
    final id = store.liveIdOfKey(_slice.agentKey(s.agent));
    if (id < 0 || !j.rowsOf(id, sk, s.skin)) return false;
    final v = j.rows, version = store.tables!.pose.version(id);
    if (!again &&
        (version != s.poseAt ||
            id != s.entity ||
            store.attaches != s.storeOf ||
            v.bind[id] != s.bind ||
            j.rowsGeneration != s.rowsOf)) {
      s
        ..frame += 1
        ..poseAt = version
        ..entity = id
        ..storeOf = store.attaches
        ..bind = v.bind[id]
        ..rowsOf = j.rowsGeneration;
    }
    s
      ..joints = v.joints
      ..jointsAt = v.jointsAt[id]
      ..rows = v.rows
      ..rowsAt = v.rowsAt[id]
      ..skinMade = s.skin
      ..poseObject = null
      ..compared = true;
    return true;
  }

  /// Makes [s]'s rows here from the world's pose of its agent over [sk].
  /// A pose without floats of its own, or none, reads each joint by name
  /// and the rest value of a joint that it lacks.
  void _ownRows(_AgentSkin s, SkeletonData sk, bool again) {
    final pose = runtime.world.pose(s.agent);
    final n = sk.joints.length;
    Float32List data;
    int at, slots;
    Object? layout;
    Object? slotOf;
    var compare = false;
    if (pose is StorePose && pose.poseKeys != null) {
      data = pose.data;
      at = pose.offset;
      slots = pose.length;
      layout = pose.poseKeys;
      slotOf = pose.poseKeys;
      compare = true;
    } else if (pose is PackedPose && pose.poseKeys != null) {
      data = pose.data;
      at = 0;
      slots = pose.length;
      layout = pose.poseKeys;
      slotOf = pose.poseKeys;
      compare = true;
    } else if (pose is PoseView) {
      layout = pose.layout;
      if (layout == null) {
        data = _noPose;
        at = 0;
        slots = 0;
      } else {
        data = pose.data;
        at = pose.offset;
        slots = pose.length;
        slotOf = pose;
      }
    } else {
      data = _byJoint(s, sk, pose);
      at = 0;
      slots = n;
      layout = JointBinds.byJoint;
    }
    final b = _jointState.binds.rowOf(sk, layout, slotOf);
    var held = false;
    if (compare) {
      final same = s.samePose(data, at, slots * 7);
      held = same && s.entity == -1 && b == s.ownBind;
    } else {
      s.poseFloats = -1;
    }
    if (held && (!s.skin || s.skinMade)) return;
    if (!held && !again) s.frame++;
    if (s.ownJoints.length < n * 16) {
      // alloc: a skeleton larger than the agent's runs
      s
        ..ownJoints = Float32List(n * 16)
        ..ownRows = Float32List(n * 12);
    }
    _jointState.kernel.pose(
      _jointState.binds.views,
      b,
      data,
      at,
      slots,
      s.ownJoints,
      0,
      s.skin ? s.ownRows : null,
      0,
    );
    s
      ..joints = s.ownJoints
      ..jointsAt = 0
      ..rows = s.ownRows
      ..rowsAt = 0
      ..skinMade = s.skin
      ..poseObject = pose
      ..compared = compare
      ..ownBind = b
      ..entity = -1;
  }

  /// [pose]'s value of each joint of [sk] by name, or its rest value, 7
  /// floats a joint in [s]'s kept list.
  Float32List _byJoint(
    _AgentSkin s,
    SkeletonData sk,
    Map<String, JointValue>? pose,
  ) {
    final n = sk.joints.length;
    // alloc: a skeleton larger than the agent's list
    if (s.flat.length < n * 7) s.flat = Float32List(n * 7);
    final f = s.flat;
    for (var k = 0; k < n; k++) {
      final j = sk.joints[k];
      final v = pose?[j.name] ?? j.rest;
      final q = v.rotation, t = v.translation, o = k * 7;
      f
        ..[o] = q.x
        ..[o + 1] = q.y
        ..[o + 2] = q.z
        ..[o + 3] = q.w
        ..[o + 4] = t.x
        ..[o + 5] = t.y
        ..[o + 6] = t.z;
    }
    return f;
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
  /// inverse, for meshes bound by their own inverse bind matrices.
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

  /// [_joints]' rows of [s]'s agent written into [out], each joint's first
  /// three rows from its joint.
  void _jointsInto(_AgentSkin s, List<String> palette, Float32List out) {
    final sk = s.skeleton;
    final idx = sk == null
        ? null
        : s.indices[palette] ??= _indicesOf(sk, palette);
    final table = s.joints, base = s.jointsAt;
    for (var k = 0; k < palette.length; k++) {
      final i = idx?[k] ?? -1;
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
}

/// A joint's posed origin, for the renderer's own samples of an agent.
extension RuntimeFrameJoints on RuntimeFrameSource {
  /// [joint]'s (16 hex digits) posed origin in [agent]'s root space into
  /// [out]; false when the agent has no skeleton or its skeleton lacks the
  /// joint.
  bool jointOrigin(String agent, String joint, Float64List out) {
    final s = _skinAt(agent);
    final sk = s.skeleton;
    final i = sk == null ? null : JointPoser.indexIn(sk, joint);
    if (i == null) return false;
    final e = s.joints, at = s.jointsAt + i * 16;
    out
      ..[0] = e[at + 12]
      ..[1] = e[at + 13]
      ..[2] = e[at + 14];
    return true;
  }
}
