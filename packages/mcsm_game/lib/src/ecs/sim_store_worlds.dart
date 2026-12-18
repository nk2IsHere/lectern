part of 'sim_store.dart';

/// The worlds of the store's entities. An unattached entity's world comes
/// from its anchor. An attached entity's world comes from its parent's world,
/// the parent's joint that it hangs from and its anchor. It moves only with
/// one of them or with its attachment. Each frame makes the worlds of the
/// attached entities that such a change reaches, parents before children.
extension _Worlds on SimStore {
  /// Writes the worlds of the unattached entities whose anchor changed, of
  /// those whose parent changed or which are new, then of the attached ones
  /// whose world may have moved, parents first. Every world is written in a
  /// frame written whole, and every attached world after a change of the
  /// live agents ([all]).
  void _writeWorlds(FrameWriter w, SimTables t, int hw, bool full, bool all) {
    final p = t.placement;
    final log = t.anchor.track;
    if (full) {
      for (var id = 1; id < hw; id++) {
        if (w.isAlive(id)) _composeWorld(p, id);
      }
    } else {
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
    if (all) {
      for (var i = 0; i < _attached.length; i++) {
        final id = _attached[i];
        if (w.isAlive(id)) _makeAttached(p, id);
      }
      return;
    }
    // The attached entities that a change reaches: their anchor or their
    // attachment changed, the world of an unattached parent changed, or
    // the pose of a parent that they hang from by a joint changed. The
    // world's own walk makes the rest in each frame.
    final f = _frame;
    for (var i = 0; i < log.length; i++) {
      _reach(w, p, log.log[i], f);
    }
    for (var i = 0; i < _reparented.length; i++) {
      _reach(w, p, _reparented[i], f);
    }
    for (var i = 0; i < _freshIds.length; i++) {
      _reach(w, p, _freshIds[i], f);
    }
    final pose = t.pose;
    for (var i = 0; i < _boneParents.length; i++) {
      final up = _boneParents[i];
      if (!w.isAlive(up) || pose.version(up) != f) continue;
      for (var k = _childStart[up]; k < _childStart[up + 1]; k++) {
        final c = _childIds[k];
        if (_boneOf[c] != null) _queue(c, f);
      }
    }
    for (var i = 0; i < _walked.length; i++) {
      if (w.isAlive(_walked[i])) _queue(_walked[i], f);
    }
    for (var d = 0; d < _queued.length; d++) {
      final list = _queued[d];
      // A world that changed queues the children, one deeper.
      for (var i = 0; i < list.length; i++) {
        final id = list[i];
        if (!w.isAlive(id)) continue;
        _makeAttached(p, id);
        if (_worldAt[id] == f) _queueChildren(id, f);
      }
      list.clear();
    }
  }

  /// Queues [id] when it is attached, and its children when its world
  /// changed in frame [f].
  void _reach(FrameWriter w, PlacementTable p, int id, int f) {
    if (!w.isAlive(id)) return;
    if (p.attached(id)) {
      _queue(id, f);
    } else if (_worldAt[id] == f) {
      _queueChildren(id, f);
    }
  }

  void _queue(int id, int f) {
    if (_queuedAt[id] == f) return;
    _queuedAt[id] = f;
    _queued[_depth[id]].add(id);
  }

  void _queueChildren(int id, int f) {
    for (var k = _childStart[id]; k < _childStart[id + 1]; k++) {
      _queue(_childIds[k], f);
    }
  }

  /// Writes the world of attached entity [id]: by the world's own walk when
  /// its parent has no entity or its chain is too deep, else from its
  /// parent's world.
  void _makeAttached(PlacementTable p, int id) {
    final up = p.parent(id);
    if (up <= 0 || _depth[id] >= _deepChain) {
      game.runtime.world.worldInto(_nameOf[id]!, _world);
      _putWorld(p, id);
      return;
    }
    _attachedWorld(p, id, up, _boneOf[id]);
  }

  /// Lists the children of each entity among the attached entities in
  /// [_attached], the parents with a child that hangs from a joint and the
  /// attached entities that the world's walk makes. Runs after
  /// [_attached] was ordered.
  void _indexChildren(PlacementTable p, int hw) {
    final start = _childStart, fill = _childFill;
    start.fillRange(0, hw + 1, 0);
    _boneParents.clear();
    _walked.clear();
    for (var i = 0; i < _attached.length; i++) {
      final id = _attached[i], up = p.parent(id);
      if (up <= 0 || _depth[id] >= _deepChain) {
        _walked.add(id);
        continue;
      }
      start[up + 1]++;
    }
    for (var e = 1; e <= hw; e++) {
      start[e] += start[e - 1];
    }
    fill.setRange(0, hw + 1, start);
    for (var i = 0; i < _attached.length; i++) {
      final id = _attached[i], up = p.parent(id);
      if (up <= 0 || _depth[id] >= _deepChain) continue;
      _childIds[fill[up]++] = id;
      if (_boneOf[id] != null && !_boneListed(up)) _boneParents.add(up);
    }
  }

  /// True when [up] is in [_boneParents] already.
  bool _boneListed(int up) {
    for (var i = 0; i < _boneParents.length; i++) {
      if (_boneParents[i] == up) return true;
    }
    return false;
  }
}
