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

/// The pools of the joints and of a mesh list among the schema's pools.
const _jointsPool = 0, _meshListPool = 1;

extension _Writes on SimStore {
  /// Writes what the frame's writes in place left. These are the whole of
  /// each entity in a frame written whole and of each new entity, the moves
  /// noted without a slot, the noted poses, the parents of the noted attachments or of every entity when
  /// the live agents changed, the moved flags, the worlds, the look keys and
  /// the camera. Returns false when a pose or a mesh list found no room in
  /// its pool.
  bool _writeFrame(FrameWriter w, SimTables t) {
    final world = game.runtime.world;
    final full = _full;
    final every = full || _liveChanged;
    final hw = w.highWater;
    parts.lap('x.sync');
    if (full) {
      for (var id = 1; id < hw; id++) {
        if (w.isAlive(id)) anchorMoved(id, _agentOf[id]!.localTransform);
      }
    } else {
      for (var i = 0; i < _freshIds.length; i++) {
        final id = _freshIds[i];
        if (w.isAlive(id)) anchorMoved(id, _agentOf[id]!.localTransform);
      }
      for (var i = 0; i < _anchoredIds.length; i++) {
        final id = _anchoredIds[i];
        if (w.isAlive(id)) anchorMoved(id, _agentOf[id]!.localTransform);
      }
    }
    parts.lap('x.anchors');
    // Every entity's pose in a frame written whole, a new entity's and each
    // noted one's come from the world, before the worlds that hang from
    // them. A new entity's pose may have changed in an earlier frame.
    if (full) {
      for (var id = 1; id < hw; id++) {
        if (!w.isAlive(id)) continue;
        if (!_writePose(w, t, id, world.pose(_nameOf[id]!))) return false;
      }
    } else {
      for (var i = 0; i < _freshIds.length; i++) {
        final id = _freshIds[i];
        if (!w.isAlive(id)) continue;
        if (!_writePose(w, t, id, world.pose(_nameOf[id]!))) return false;
      }
      for (var i = 0; i < _posedIds.length; i++) {
        final id = _posedIds[i];
        if (!w.isAlive(id) || _fresh[id] != 0) continue;
        if (!_writePose(w, t, id, world.pose(_nameOf[id]!))) return false;
      }
      _markMixed(w, t);
    }
    parts.lap('x.poses');
    _parents(w, t, hw, every);
    parts.lap('x.parents');
    _writeMoved(w, t, hw, full);
    parts.lap('x.moved');
    _writeWorlds(w, t, hw, full, every);
    parts.lap('x.worlds');
    if (!_writeLooks(w, t, hw)) return false;
    parts.lap('x.looks');
    _writeCamera(t);
    return true;
  }

  /// Writes the parents of the entities whose attachment was noted, or of
  /// every entity with [every]. Lists the entities whose parent changed and,
  /// when one did, the attached entities with parents before their
  /// children.
  void _parents(FrameWriter w, SimTables t, int hw, bool every) {
    final p = t.placement, a = t.attachment;
    _reparented.clear();
    if (every) {
      for (var id = 1; id < hw; id++) {
        if (!w.isAlive(id)) continue;
        _reparent(p, id);
        _writeAttachment(a, id);
      }
    } else {
      for (var i = 0; i < _locatedIds.length; i++) {
        final id = _locatedIds[i];
        if (!w.isAlive(id)) continue;
        _reparent(p, id);
        _writeAttachment(a, id);
      }
    }
    if (every || _reparented.isNotEmpty) _orderAttached(w, p, hw);
  }

  /// Writes the runtime attachment record of [id]'s name as the world holds
  /// it, when it changed.
  void _writeAttachment(AttachmentTable a, int id) {
    final world = game.runtime.world, key = _nameOf[id]!;
    final located = world.recorded(key);
    final li = located ? world.recordedLocation(key) : null;
    final agent = li == null ? 0 : _str(li.agent);
    final node = li == null ? 0 : _str(li.node);
    var same =
        a.located(id) == located &&
        a.placed(id) == (li != null) &&
        a.agent(id) == agent &&
        a.node(id) == node;
    if (li != null) {
      for (var k = 0; same && k < 4; k++) {
        same = a.rotation(id, k) == li.rotation[k];
      }
      for (var k = 0; same && k < 3; k++) {
        same = a.translation(id, k) == li.translation[k];
      }
    }
    if (same) return;
    a
      ..setLocated(id, located)
      ..setPlaced(id, li != null)
      ..setAgent(id, agent)
      ..setNode(id, node);
    for (var k = 0; k < 4; k++) {
      a.setRotation(id, k, li == null ? 0 : li.rotation[k]);
    }
    for (var k = 0; k < 3; k++) {
      a.setTranslation(id, k, li == null ? 0 : li.translation[k]);
    }
  }

  void _reparent(PlacementTable p, int id) {
    if (!_parent(p, id)) return;
    _reparented.add(id);
    _reparentAt[id] = _frame;
  }

  /// Lists the attached entities by the count of attachments up their
  /// chains, in the order of their ids within a count.
  void _orderAttached(FrameWriter w, PlacementTable p, int hw) {
    final attached = _byDepth..clear();
    final start = _depthStart..fillRange(0, _depthStart.length, 0);
    for (var id = 1; id < hw; id++) {
      if (!w.isAlive(id) || !p.attached(id)) continue;
      attached.add(id);
      // A loop or a chain that AgentWorld.worldInto cuts stops at
      // _deepChain.
      var depth = 1;
      var up = p.parent(id);
      while (up > 0 && depth < _deepChain && p.attached(up)) {
        depth++;
        up = p.parent(up);
      }
      _depth[id] = depth;
      start[depth + 1]++;
    }
    for (var d = 1; d < start.length; d++) {
      start[d] += start[d - 1];
    }
    final out = _attached..clear();
    for (var i = 0; i < attached.length; i++) {
      out.add(attached[i]);
    }
    for (var i = 0; i < attached.length; i++) {
      final id = attached[i];
      out[start[_depth[id]]++] = id;
    }
  }

  /// Writes the moved flags. A flag is set for an entity that a chore moves
  /// in this frame and cleared for one that it moved in the frame before
  /// and moves no more. A frame written whole writes every flag.
  void _writeMoved(FrameWriter w, SimTables t, int hw, bool full) {
    final stamp = ++_movedStamp;
    final now = _movedNow..clear();
    game.runtime.states.forEach(_noteMoved_);
    final p = t.placement;
    if (full) {
      for (var id = 1; id < hw; id++) {
        if (w.isAlive(id)) p.setMoved(id, _movedAt[id] == stamp);
      }
    } else {
      for (var i = 0; i < now.length; i++) {
        if (w.isAlive(now[i])) p.setMoved(now[i], true);
      }
      final before = _movedBefore;
      for (var i = 0; i < before.length; i++) {
        final id = before[i];
        if (_movedAt[id] != stamp && w.isAlive(id)) p.setMoved(id, false);
      }
    }
    _movedNow = _movedBefore;
    _movedBefore = now;
  }

  /// Writes the worlds of the unattached entities whose anchor changed, of
  /// those whose parent changed or which are new, then of the attached ones
  /// whose world may have moved, parents first. Every world is written in a
  /// frame written whole.
  void _writeWorlds(FrameWriter w, SimTables t, int hw, bool full, bool all) {
    final p = t.placement;
    if (full) {
      for (var id = 1; id < hw; id++) {
        if (w.isAlive(id)) _composeWorld(p, id);
      }
    } else {
      final log = t.anchor.track;
      for (var i = 0; i < log.length; i++) {
        final id = log.log[i];
        if (w.isAlive(id)) _composeWorld(p, id);
      }
      for (var i = 0; i < _reparented.length; i++) {
        if (w.isAlive(_reparented[i])) _composeWorld(p, _reparented[i]);
      }
      for (var i = 0; i < _freshIds.length; i++) {
        if (w.isAlive(_freshIds[i])) _composeWorld(p, _freshIds[i]);
      }
    }
    final anchor = t.anchor, pose = t.pose, f = _frame;
    for (var i = 0; i < _attached.length; i++) {
      final id = _attached[i];
      if (!w.isAlive(id)) continue;
      final up = p.parent(id);
      if (up <= 0 || _depth[id] >= _deepChain) {
        game.runtime.world.worldInto(_nameOf[id]!, _world);
        _putWorld(p, id);
        continue;
      }
      // The world is the parent's world, times its joint under its pose
      // when the attachment names one, times the anchor. It moves only
      // with one of them or with the attachment.
      final bone = _boneOf[id];
      if (!all &&
          anchor.version(id) != f &&
          _worldAt[up] != f &&
          _reparentAt[id] != f &&
          (bone == null || pose.version(up) != f)) {
        continue;
      }
      _attachedWorld(p, id, up, bone);
    }
  }

  /// Makes the world of attached entity [id] from the world of its parent
  /// [up] that this frame wrote. The products are those of
  /// AgentWorld.worldInto, the parent's world times its joint [bone] times
  /// the entity's anchor.
  void _attachedWorld(PlacementTable p, int id, int up, String? bone) {
    final pm = _parentWorld, ps = pm.storage;
    for (var k = 0; k < 16; k++) {
      ps[k] = p.world(up, k);
    }
    final world = game.runtime.world;
    if (bone != null) {
      final j = world.jointLocal(_nameOf[up]!, bone, into: _jointScratch);
      if (j != null) pm.multiply(j);
    }
    final tr = _agentOf[id]!.localTransform;
    _turn.setValues(tr[3], tr[4], tr[5], tr[6]);
    _at.setValues(tr[0], tr[1], tr[2]);
    _world.setFromTranslationRotationScale(_at, _turn, SimStore._one);
    pm.multiply(_world);
    _world.setFrom(pm);
    _putWorld(p, id);
  }

  /// Writes the world of unattached entity [id] from its anchor.
  void _composeWorld(PlacementTable p, int id) {
    if (p.attached(id)) return;
    // AgentWorld.worldInto of an unattached agent is its anchor composed
    // through float32 values, as the anchor's JointValue holds them.
    final tr = _agentOf[id]!.localTransform;
    _turn.setValues(tr[3], tr[4], tr[5], tr[6]);
    _at.setValues(tr[0], tr[1], tr[2]);
    _world.setFromTranslationRotationScale(_at, _turn, SimStore._one);
    _putWorld(p, id);
  }

  /// Writes [_world] as [id]'s world and stamps the frame when it changed.
  void _putWorld(PlacementTable p, int id) {
    final m = _world.storage;
    for (var k = 0; k < 16; k++) {
      if (!_sameBits(p.world(id, k), m[k])) {
        p.writeWorld(id, m);
        _worldAt[id] = _frame;
        return;
      }
    }
  }

  /// [id]'s parent as [AgentWorld.parentOf] gives it and the joint of the
  /// parent that it hangs from. Returns true when either changed.
  bool _parent(PlacementTable p, int id) {
    final li = game.runtime.world.parentOf(_nameOf[id]!);
    final attached = li != null && li.attached;
    final bone =
        !attached ||
            li.node == LocationInfo.rootNode ||
            li.node == symbolOf(li.agent)
        ? null
        : li.node;
    final boneChanged = bone != _boneOf[id];
    _boneOf[id] = bone;
    final parent = attached ? _idOfName(li.agent) : -1;
    final hi = attached ? _hexWord(li.node, 0) : 0;
    final lo = attached ? _hexWord(li.node, 8) : 0;
    if (p.parent(id) == parent &&
        p.nodeHi(id) == hi &&
        p.nodeLo(id) == lo &&
        p.attached(id) == attached) {
      return boneChanged;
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
    if (id <= 0 || _movedAt[id] == _movedStamp) return;
    _movedAt[id] = _movedStamp;
    _movedNow.add(id);
  }

  /// Writes [pose] of [id] into its joints. Returns false when the pool has
  /// no room for it.
  bool _writePose(
    FrameWriter w,
    SimTables t,
    int id,
    Map<String, JointValue>? pose,
  ) {
    final p = t.pose;
    if (pose is! PoseView) _unplace(id);
    if (pose == null) {
      p
        ..setSkeleton(id, -1)
        ..resizeJoints(id, 0);
      return true;
    }
    if (pose is PoseView) {
      // The engine's pose: its floats in the chore pose store, copied whole.
      // A pose over a skeleton with repeated joint names has one value per
      // name, as a map that is not over a skeleton.
      final sk = pose.skeleton, n = pose.length;
      if (!w.fitsPool(_jointsPool, id, n)) {
        _growJoints = true;
        return false;
      }
      p.setSkeleton(id, sk == null ? -2 : _skeletonId(sk));
      final flat = _flatOf(n);
      if (n > 0) flat.setRange(0, n * 7, pose.data, pose.offset);
      p.writeJoints(id, flat);
      _place(id, pose, p.jointsOffset(id));
      copiedPoses++;
      return true;
    }
    final values = _otherValues(pose);
    final n = values.length;
    if (!w.fitsPool(_jointsPool, id, n)) {
      _growJoints = true;
      return false;
    }
    p.setSkeleton(id, -2);
    final flat = _flatOf(n);
    for (var i = 0, o = 0; i < n; i++, o += 7) {
      final q = values[i].rotation.storage, v = values[i].translation.storage;
      flat
        ..[o] = q[0]
        ..[o + 1] = q[1]
        ..[o + 2] = q[2]
        ..[o + 3] = q[3]
        ..[o + 4] = v[0]
        ..[o + 5] = v[1]
        ..[o + 6] = v[2];
    }
    p.writeJoints(id, flat);
    return true;
  }

  /// True when the pose mix wrote [view], the world pose of [key], into
  /// the `Pose` of its entity in the open slot in this frame.
  bool _mixedInPlace(String key, PoseView view) {
    final e = view.entity, slots = e.slots, poses = _poses;
    if (!view.world ||
        slots == null ||
        poses == null ||
        !identical(e.store, poses)) {
      return false;
    }
    final c = e.id;
    if (c < 0 || c >= _simOfChore.length) return false;
    final id = _simOfChore[c];
    return id > 0 &&
        id < _choreOf.length &&
        _choreOf[id] == c &&
        _nameOf[id] == key &&
        poses.wroteOut(c, _frame, view.range, slots.length, slots.row);
  }

  /// Gives the pose store's entity of [view] a place at float [at] of [id]'s
  /// `Pose`, where the pose mix writes it from the next run on.
  void _place(int id, PoseView view, int at) {
    final e = view.entity, slots = e.slots, poses = _poses;
    if (slots == null || poses == null || !identical(e.store, poses)) {
      _unplace(id);
      return;
    }
    final c = e.id;
    final had = _choreOf[id];
    if (had != c) {
      _unplace(id);
      if (c >= _simOfChore.length) _growChores(c);
      final other = _simOfChore[c];
      if (other > 0 && other < _choreOf.length && _choreOf[other] == c) {
        _choreOf[other] = -1;
      }
      _simOfChore[c] = id;
      _choreOf[id] = c;
      if (_listed[id] == 0) {
        _listed[id] = 1;
        _placedIds.add(id);
      }
    }
    poses.placeOut(c, at, slots.length, slots.row);
  }

  // alloc-cold: a pose store entity above any placed before
  void _growChores(int c) {
    final n = (c + 1) * 2, had = _simOfChore.length;
    _simOfChore = Int32List(n)..setRange(0, had, _simOfChore);
  }

  /// Drops the place of [id]'s pose, after which its writes are copies.
  void _unplace(int id) {
    if (id >= _choreOf.length) return;
    final c = _choreOf[id];
    if (c < 0) return;
    _choreOf[id] = -1;
    if (_simOfChore[c] == id) _simOfChore[c] = 0;
    _poses?.placeOut(c, -1, 0, 0);
  }

  /// Marks the `Pose` of each placed entity whose bits the pose mix changed
  /// in the open slot. Marks the pages that its joints cover too. Drops the
  /// entities without a place from the list.
  void _markMixed(FrameWriter w, SimTables t) {
    final poses = _poses;
    if (poses == null) return;
    final ids = _placedIds, p = t.pose;
    final poolAt = w.layout.poolData[_jointsPool];
    var kept = 0;
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i], c = _choreOf[id];
      if (c < 0 || !w.isAlive(id)) {
        _listed[id] = 0;
        continue;
      }
      ids[kept++] = id;
      if (!poses.movedOut(c, _frame)) continue;
      mixedPoses++;
      final n = p.jointsLength(id) * 7;
      if (n == 0) continue;
      final o = p.jointsOffset(id);
      final r = w.rowOf(id);
      p.view(w.chunkOf(id));
      final first = poolAt + o * 4, last = poolAt + (o + n) * 4 - 1;
      for (var g = first >> chunkShift; g <= last >> chunkShift; g++) {
        p.poolChangedRow(r, g == first >> chunkShift ? first : g << chunkShift);
      }
    }
    ids.length = kept;
  }

  /// A kept list of the floats of [n] joints.
  Float32List _flatOf(int n) {
    if (n < _flatViews.length) {
      if (_flatViews[n] case final v?) return v;
    }
    return _newFlat(n);
  }

  // alloc-cold: a pose of a length that no pose had before
  Float32List _newFlat(int n) {
    if (_flat.length < n * 7) {
      _flat = Float32List(n * 7 * 2);
      _flatViews.clear();
    }
    while (_flatViews.length <= n) {
      _flatViews.add(null);
    }
    return _flatViews[n] = Float32List.sublistView(_flat, 0, n * 7);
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

/// The count of attachments up a chain from which the world of an attached
/// entity is made by AgentWorld.worldInto itself, which stops at 16.
const _deepChain = 15;

/// Whether two floats of float32 values have the same bits.
bool _sameBits(double a, double b) =>
    a == b && (a != 0 || a.isNegative == b.isNegative);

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
