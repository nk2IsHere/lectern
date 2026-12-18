part of 'runtime_frame_source.dart';

/// The state that a frame source keeps to make again only the values of
/// the agents that the replica's snapshots changed ([SnapshotChanges]). Its
/// indexes of the agents by name, by the parent that each is attached to
/// and by the agent that poses each are made in a walk of every agent.
final class _ChangeWalk {
  /// The agent list and the snapshot serial of the last walk with the
  /// values that every agent's frame values read, as that walk read them.
  List<SceneAgent>? list;
  int serial = -1, epoch = -1, reads = -1, locations = -1, skinGen = -1;

  /// The sim store reader's serial at that walk, -1 without a store.
  int storeSerial = -1;
  bool cacheable = false;
  Object? hidden, marks;

  /// Set when a walk changed what the indexes hold. The next walk makes
  /// every agent's values.
  bool stale = true;

  /// The first agent of each lower-cased name, of each parent's and of each
  /// posing agent's name. The next ones are linked from it.
  // alloc: once per frame source
  final byName = KeptMap<String, _LiveAgent>();
  // alloc: once per frame source
  final children = KeptMap<String, _LiveAgent>();
  // alloc: once per frame source
  final sharers = KeptMap<String, _LiveAgent>();

  /// The first agent of each entity of the sim's store, null for an entity
  /// without an agent in the list.
  // alloc: once per frame source
  final byEntity = KeptList<_LiveAgent?>();

  /// The agents whose values change without a snapshot, the text agents and
  /// those that face the camera.
  // alloc: once per frame source
  final always = KeptList<_LiveAgent>();

  /// The agents made in each of the last [ring] walks by walk. [everyAt] is
  /// the last walk that made every agent.
  static const ring = 4;
  // alloc: once per frame source
  final made = [for (var i = 0; i < ring; i++) KeptList<_LiveAgent>()];
  int everyAt = 0;

  /// The checks of [RuntimeFrameSource._checkWalk] and the values that
  /// differed.
  int checks = 0, misses = 0;

  /// The walks of the changed agents, the agents that they made and the
  /// walks of every agent.
  int changeWalks = 0, madeAgents = 0, everyWalks = 0;

  /// The agents' look keys asked of the property store and read again.
  int keyAsks = 0, keyReads = 0;
}

/// MCSM_CHANGE_CHECK=1 makes every agent's values again after each walk of
/// the changed agents and reports the values that differ.
final _checkChanges = Platform.environment['MCSM_CHANGE_CHECK'] == '1';

extension _ChangeWalks on RuntimeFrameSource {
  /// Makes the values of the agents of [list] that the snapshots since the
  /// last walk changed, of the agents attached to them or posed by them and
  /// of [_ChangeWalk.always]. Returns false when the walk must make every
  /// agent's values.
  bool _walkChanges(List<SceneAgent> list) {
    final c = changes, w = _walk, slice = _slice;
    if (c == null ||
        w.stale ||
        !identical(list, w.list) ||
        !c.knownSince(w.serial) ||
        !identical(hostHidden, w.hidden) ||
        !identical(runtime.props.keyMarks, w.marks) ||
        w.epoch != slice.agentEpoch ||
        w.reads != slice.snapReads ||
        w.cacheable != slice.namesCacheable ||
        !_locationsKnown(c) ||
        w.skinGen != _skinGen ||
        w.storeSerial != (_store?.serial ?? -1)) {
      return false;
    }
    for (var s = w.serial + 1; s <= c.serial; s++) {
      final located = c.locatedOf(s);
      for (var i = 0; i < located.length; i++) {
        if (!_parentsHeld(located[i])) return false;
      }
    }
    final made = w.made[_stamp & (_ChangeWalk.ring - 1)]..clear();
    for (var s = w.serial + 1; s <= c.serial; s++) {
      final names = c.namesOf(s);
      for (var i = 0; i < names.length; i++) {
        _markName(names[i], made);
      }
      final ids = c.entitiesOf(s);
      for (var i = 0; i < ids.length; i++) {
        _markEntity(ids[i], made);
      }
    }
    for (var i = 0; i < w.always.length; i++) {
      _mark(w.always[i], made);
    }
    for (var i = 0; i < made.length; i++) {
      final l = made[i];
      final posed = l._posed, facing = l.facing, text = l._isText;
      _update(l, l._entry);
      // An agent posed by another agent, or that faces the camera or shows
      // text where it did not, is in other places of the indexes.
      if (!identical(posed, l._posed) ||
          facing != l.facing ||
          text != l._isText) {
        w.stale = true;
      }
    }
    w
      ..serial = c.serial
      ..locations = runtime.world.locationVersion
      ..changeWalks += 1
      ..madeAgents += made.length;
    return true;
  }

  /// Returns true when the world's attachments are those of the last walk
  /// or every change since is a snapshot's change of named agents
  /// ([SnapshotChanges.locatedOf]).
  bool _locationsKnown(SnapshotChanges c) {
    final now = runtime.world.locationVersion;
    return now == _walk.locations || now == c.locationsAt;
  }

  /// Returns true when each agent of lower-cased [name] hangs from the agent
  /// that the indexes of the last walk of every agent hold for it.
  bool _parentsHeld(String name) {
    for (var l = _walk.byName[name]; l != null; l = l._nextSameName) {
      final li = _parentOf(l);
      final parent = li != null && li.attached ? lowerName(li.agent) : null;
      if (parent != l._indexedParent) return false;
    }
    return true;
  }

  /// Marks the agents of lower-cased [name] and the agents that hang from
  /// it or that it poses.
  void _markName(String name, List<_LiveAgent> made) {
    final first = _walk.byName[name];
    if (first == null) {
      _markDependents(name, made);
      return;
    }
    for (_LiveAgent? l = first; l != null; l = l._nextSameName) {
      _mark(l, made);
    }
  }

  /// Marks the agents of entity [id] of the sim's store and the agents that
  /// hang from them or that they pose. An entity without an agent in the
  /// list marks by its name.
  void _markEntity(int id, List<_LiveAgent> made) {
    final byEntity = _walk.byEntity;
    if (id < byEntity.length) {
      if (byEntity[id] case final first?) {
        for (_LiveAgent? l = first; l != null; l = l._nextSameName) {
          _mark(l, made);
        }
        return;
      }
    }
    final names = _store!.names;
    if (id < names.length) {
      if (names[id] case final name?) _markName(name, made);
    }
  }

  void _mark(_LiveAgent l, List<_LiveAgent> made) {
    if (l._markAt == _stamp) return;
    l._markAt = _stamp;
    made.add(l);
    for (var c = l._children; c != null; c = c._nextChild) {
      _mark(c, made);
    }
    for (var c = l._sharers; c != null; c = c._nextSharer) {
      _mark(c, made);
    }
  }

  void _markDependents(String name, List<_LiveAgent> made) {
    final w = _walk;
    for (var l = w.children[name]; l != null; l = l._nextChild) {
      _mark(l, made);
    }
    for (var l = w.sharers[name]; l != null; l = l._nextSharer) {
      _mark(l, made);
    }
  }

  // alloc-cold: a walk of every agent, at a change of the agent list, the
  // scenes, the attachments or the texture swaps
  /// Makes the indexes of [list] after a walk of every agent.
  void _walkedAll(List<SceneAgent> list) {
    final c = changes, w = _walk, slice = _slice;
    w
      ..everyAt = _stamp
      ..everyWalks += 1;
    if (c == null) return;
    w
      ..byName.clear()
      ..children.clear()
      ..sharers.clear()
      ..always.clear();
    for (var i = 0; i < list.length; i++) {
      final l = list[i] as _LiveAgent;
      final lower = lowerName(l.name);
      l._nextSameName = w.byName[lower];
      w.byName[lower] = l;
      l
        .._nextChild = null
        .._indexedParent = null;
      final li = _parentOf(l);
      if (li != null && li.attached) {
        final p = lowerName(li.agent);
        l
          .._nextChild = w.children[p]
          .._indexedParent = p;
        w.children[p] = l;
      }
      l._nextSharer = null;
      final posed = l._posed;
      if (l._skeleton != null && posed != null && posed != l.name) {
        final p = lowerName(posed);
        l._nextSharer = w.sharers[p];
        w.sharers[p] = l;
      }
      if (l.facing || l._isText == true) w.always.add(l);
    }
    // Each agent's dependents and each entity's first agent, now that the
    // indexes are whole.
    final store = _store, byEntity = w.byEntity;
    byEntity.fillRange(0, byEntity.length, null);
    for (var i = 0; i < list.length; i++) {
      final l = list[i] as _LiveAgent;
      final lower = lowerName(l.name);
      l
        .._children = w.children[lower]
        .._sharers = w.sharers[lower];
      if (store == null) continue;
      final id = _entityOf(l, store);
      if (id < 0) continue;
      while (byEntity.length <= id) {
        byEntity.add(null);
      }
      byEntity[id] = w.byName[lower];
    }
    w
      ..storeSerial = store?.serial ?? -1
      ..list = list
      ..serial = c.serial
      ..hidden = hostHidden
      ..marks = runtime.props.keyMarks
      ..epoch = slice.agentEpoch
      ..reads = slice.snapReads
      ..cacheable = slice.namesCacheable
      ..locations = runtime.world.locationVersion
      ..skinGen = _skinGen
      ..stale = false;
  }

  /// Adds to [out] the agents made after walk [since] ([ChangedAgents]).
  bool _changedSince(int since, List<SceneAgent> out) {
    final w = _walk;
    if (changes == null ||
        w.everyAt > since ||
        _stamp - since > _ChangeWalk.ring) {
      return false;
    }
    for (var s = since + 1; s <= _stamp; s++) {
      out.addAll(w.made[s & (_ChangeWalk.ring - 1)]);
    }
    return true;
  }

  /// Whether [l]'s pose is the pose object [had] that it was made from and
  /// is no packed pose or pose of the sim store. A walk of every agent gives such a pose a new
  /// version in each frame, whose rows are the same.
  static bool _heldUnpacked(Object? had, _LiveAgent l) {
    final now = (l._poseSkin as _AgentSkin?)?.poser?.pose;
    return had is! PackedPose && had is! StorePose && identical(had, now);
  }

  // alloc-cold: MCSM_CHANGE_CHECK runs only
  /// Makes every agent's values of [list] again after a walk of the changed
  /// agents and reports each value that the walk left otherwise.
  void _checkWalk(List<SceneAgent> list) {
    final w = _walk;
    final kept = [
      for (final a in list)
        if (a case final _LiveAgent l)
          (
            l,
            l._changedAt,
            l._version,
            l._set,
            l._visible,
            l._meshes,
            l._posed,
            l.facing,
            l._text,
            l._placedAt >= l._changedAt ? l._placeVersion : null,
            l._framedAt >= l._changedAt ? (l._position, l._rotation) : null,
            l._poseAt >= l._changedAt ? l._poseVersion : null,
            (l._poseSkin as _AgentSkin?)?.poser?.pose,
          ),
    ];
    for (final a in list) {
      final l = a as _LiveAgent;
      _update(l, l._entry);
    }
    for (final (
          l,
          made,
          version,
          set,
          visible,
          meshes,
          posed,
          facing,
          text,
          place,
          frame,
          pose,
          posedBy,
        )
        in kept) {
      w.checks++;
      final why = <String>[
        if (version != l._version) 'keys version',
        if (!identical(set, l._set)) 'keys set',
        if (visible != l._visible) 'visibility',
        if (!identical(meshes, l._meshes)) 'meshes',
        if (!identical(posed, l._posed)) 'posing agent',
        if (facing != l.facing) 'facing',
        if (text != l._text) 'text',
        if (place != null && place != l.placeVersion) 'world',
        if (frame != null &&
            (!identical(frame.$1, l.position) ||
                !identical(frame.$2, l.rotation)))
          'position',
        if (pose != null && pose != l.poseVersion && !_heldUnpacked(posedBy, l))
          'pose',
      ];
      // An agent whose values held keeps the walk that made them.
      if (why.isEmpty) {
        if (l._markAt != _stamp) l._changedAt = made;
        continue;
      }
      if (++w.misses <= 40) {
        stderr.writeln(
          'change check t=${runtime.time.toStringAsFixed(3)}: ${l.name} '
          'kept its ${why.join(', ')}',
        );
      }
    }
  }
}
