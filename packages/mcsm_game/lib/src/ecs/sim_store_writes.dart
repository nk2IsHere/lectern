part of 'sim_store.dart';

/// The keys of the agent's property set that the store holds, as the
/// frame source reads them.
final _kVisible = keyOf('Runtime: Visible');
final _kFacing = keyOf('Camera Facing');
final _kMesh = keyOf('D3D Mesh');
final _kMeshList = keyOf('D3D Mesh List');
final _kShare = keyOf('Render Share Skeleton With Agent');

/// The same keys by the numbers of their marks.
final _lookMarks = [
  for (final k in const [
    'Runtime: Visible',
    'Camera Facing',
    'D3D Mesh',
    'D3D Mesh List',
    'Render Share Skeleton With Agent',
  ])
    PropKeys.named(k),
];

/// The pool of a mesh list among the schema's pools.
const _meshListPool = 2;

extension _Writes on SimStore {
  /// Writes every entity's components of this frame. Returns false when a
  /// pose or a mesh list found no room in its pool.
  bool _writeFrame(FrameWriter w, SimTables t) {
    final world = game.runtime.world;
    final parents =
        _full || _liveChanged || world.locationVersion != _locationVersion;
    _locationVersion = world.locationVersion;
    _movedStamp++;
    game.runtime.states.forEach(_noteMoved_);
    final hw = w.highWater;
    for (var id = 1; id < hw; id++) {
      if (w.isAlive(id)) _place(t, id, parents);
    }
    // Every entity's poses in a frame written whole and a new entity's come
    // from the world. A new entity's poses may have crossed in the delta of
    // an earlier frame.
    for (var id = 1; id < hw; id++) {
      if (!w.isAlive(id) || (!_full && _fresh[id] == 0)) continue;
      final name = _nameOf[id]!;
      if (!_writePose(w, t, id, world.pose(name), false) ||
          !_writePose(w, t, id, world.pose(name, absolute: true), true)) {
        return false;
      }
    }
    if (!_full) {
      for (var i = 0; i < _posed.length; i++) {
        final name = _posed[i];
        final id = _idOfName(name);
        if (id <= 0 || _fresh[id] != 0) continue;
        final absolute = _posedAbsolute[i] != 0;
        final pose = world.pose(name, absolute: absolute);
        if (!_writePose(w, t, id, pose, absolute)) return false;
      }
    }
    if (!_writeLooks(w, t, hw)) return false;
    _writeCamera(t);
    return true;
  }

  /// Writes [id]'s anchor, its parent when the attachments may have
  /// changed, its moved flag and its world. An attached agent's world is
  /// written each frame, as its parent may move, and an unattached one's
  /// when its anchor or its parent moved.
  void _place(SimTables t, int id, bool parents) {
    final a = _agentOf[id]!;
    final tr = a.localTransform;
    final anchor = t.anchor, placement = t.placement;
    for (var k = 0; k < 7; k++) {
      anchor.setLocal(id, k, tr[k]);
    }
    final moved = anchor.version(id) == _frame;
    var parentMoved = false;
    if (parents) parentMoved = _parent(placement, id);
    placement.setMoved(id, _movedAt[id] == _movedStamp);
    final m = _world;
    if (placement.attached(id)) {
      game.runtime.world.worldInto(_nameOf[id]!, m);
    } else if (moved || parentMoved || _full || _fresh[id] != 0) {
      // AgentWorld.worldInto of an unattached agent is its anchor composed
      // through float32 values, as the anchor's JointValue holds them.
      _turn.setValues(tr[3], tr[4], tr[5], tr[6]);
      _at.setValues(tr[0], tr[1], tr[2]);
      m.setFromTranslationRotationScale(_at, _turn, SimStore._one);
    } else {
      return;
    }
    placement.writeWorld(id, m.storage);
  }

  /// [id]'s parent as [AgentWorld.parentOf] gives it. Returns true when it
  /// changed.
  bool _parent(PlacementTable p, int id) {
    final li = game.runtime.world.parentOf(_nameOf[id]!);
    final attached = li != null && li.attached;
    final parent = attached ? _idOfName(li.agent) : -1;
    final hi = attached ? _hexWord(li.node, 0) : 0;
    final lo = attached ? _hexWord(li.node, 8) : 0;
    if (p.parent(id) == parent &&
        p.nodeHi(id) == hi &&
        p.nodeLo(id) == lo &&
        p.attached(id) == attached) {
      return false;
    }
    p
      ..setParent(id, parent)
      ..setNodeHi(id, hi)
      ..setNodeLo(id, lo)
      ..setAttached(id, attached);
    return true;
  }

  void _noteMoved(String agent, AgentState s) {
    if (s.mover == null && s.moverAdditive == null) return;
    final id = _idOfName(agent);
    if (id > 0) _movedAt[id] = _movedStamp;
  }

  /// Writes [pose] of [id] into its joints, or its absolute joints with
  /// [absolute]. Returns false when the pool has no room for it.
  bool _writePose(
    FrameWriter w,
    SimTables t,
    int id,
    Map<String, JointValue>? pose,
    bool absolute,
  ) {
    final p = t.pose;
    final pool = absolute ? 1 : 0;
    if (pose == null) {
      absolute ? p.setAbsSkeleton(id, -1) : p.setSkeleton(id, -1);
      absolute ? p.resizeAbsJoints(id, 0) : p.resizeJoints(id, 0);
      return true;
    }
    final sk = poseSkeleton(pose);
    final values = sk == null ? _otherValues(pose) : poseValues(pose)!;
    final n = values.length;
    if (!w.fitsPool(pool, id, n)) {
      absolute ? _growAbs = true : _growJoints = true;
      return false;
    }
    final skeleton = sk == null ? -2 : _packer.skeletonId(sk);
    if (absolute) {
      p
        ..setAbsSkeleton(id, skeleton)
        ..resizeAbsJoints(id, n);
      for (var i = 0; i < n; i++) {
        final q = values[i].rotation.storage;
        final v = values[i].translation.storage;
        p
          ..setAbsJoints(id, i, 0, q[0])
          ..setAbsJoints(id, i, 1, q[1])
          ..setAbsJoints(id, i, 2, q[2])
          ..setAbsJoints(id, i, 3, q[3])
          ..setAbsJoints(id, i, 4, v[0])
          ..setAbsJoints(id, i, 5, v[1])
          ..setAbsJoints(id, i, 6, v[2]);
      }
    } else {
      p
        ..setSkeleton(id, skeleton)
        ..resizeJoints(id, n);
      for (var i = 0; i < n; i++) {
        final q = values[i].rotation.storage;
        final v = values[i].translation.storage;
        p
          ..setJoints(id, i, 0, q[0])
          ..setJoints(id, i, 1, q[1])
          ..setJoints(id, i, 2, q[2])
          ..setJoints(id, i, 3, q[3])
          ..setJoints(id, i, 4, v[0])
          ..setJoints(id, i, 5, v[1])
          ..setJoints(id, i, 6, v[2]);
      }
    }
    return true;
  }

  // alloc-cold: a pose not over a skeleton, which Lua or a test makes
  List<JointValue> _otherValues(Map<String, JointValue> pose) =>
      pose.values.toList(growable: false);

  /// Reads the keys of each entity whose property set may have moved them.
  /// These are every entity in a frame written whole and a new one, else,
  /// when one of the keys was written since the last read, each entity
  /// whose set moved. Returns false when a mesh list found no room.
  bool _writeLooks(FrameWriter w, SimTables t, int hw) {
    final marks = game.runtime.props.keyMarks;
    var written = _full;
    for (var i = 0; i < _lookMarks.length && !written; i++) {
      written = marks.markOf(_lookMarks[i]) > _lookTick;
    }
    _lookTick = marks.tick;
    for (var id = 1; id < hw; id++) {
      if (!w.isAlive(id)) continue;
      final x = _setOf[id]!;
      if (_fresh[id] == 0 && !_full) {
        if (!written) continue;
        final v = x.deepVersion;
        if (v == _deep[id]) continue;
      }
      _deep[id] = x.deepVersion;
      if (!_readLook(w, t, id, x)) return false;
    }
    return true;
  }

  bool _readLook(FrameWriter w, SimTables t, int id, PropSet x) {
    t.visibility.setVisible(id, x.get(_kVisible)?.value != false);
    final l = t.lookState;
    final one = x.get(_kMesh)?.value, list = x.get(_kMeshList)?.value;
    final share = x.get(_kShare)?.value;
    l
      ..setFacing(id, x.get(_kFacing)?.value == true)
      ..setMeshSet(id, one != null)
      ..setMesh(id, _meshId(one))
      ..setListSet(id, list != null)
      ..setShare(id, share is String && share.isNotEmpty ? _str(share) : 0);
    final n = list is List ? list.length : 0;
    if (!w.fitsPool(_meshListPool, id, n)) {
      _growMeshes = true;
      return false;
    }
    l.resizeMeshList(id, n);
    for (var i = 0; i < n; i++) {
      l.setMeshList(id, i, _meshId((list as List)[i]));
    }
    return true;
  }

  /// A mesh key's value with the two forms that the frame source reads kept
  /// apart. A handle's file is twice its string id plus one, a plain string
  /// twice its id, anything else 0.
  int _meshId(Object? v) => switch (v) {
    {'file': final String f} => _str(f) << 1 | 1,
    final String s => _str(s) << 1,
    _ => 0,
  };

  void _writeCamera(SimTables t) {
    final c = game.runtime.camera.current;
    if (!_full && identical(c, _camera)) return;
    _camera = c;
    final cam = t.camera;
    if (c == null) {
      cam
        ..setAgent(0, 0)
        ..setFov(0, 0)
        ..setNear(0, 0)
        ..setFar(0, 0);
      return;
    }
    cam
      ..setAgent(0, _str(c.agent))
      ..setFov(0, c.fovDegrees)
      ..setNear(0, c.near)
      ..setFar(0, c.far);
  }
}

/// The 32-bit word of eight hex digits of [s] from [at], 0 for a string
/// too short.
int _hexWord(String s, int at) {
  if (s.length < at + 8) return 0;
  var v = 0;
  for (var i = at; i < at + 8; i++) {
    final c = s.codeUnitAt(i) | 0x20;
    v = v << 4 | (c <= 0x39 ? c - 0x30 : c - 0x57);
  }
  return v;
}
