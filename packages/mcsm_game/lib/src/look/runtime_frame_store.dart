part of 'runtime_frame_source.dart';

/// The reads of a frame source over a replica that reads the sim's store,
/// which take the worlds of attached agents and the keys of [_Keyed] from
/// the bound slot.
extension _StoreReads on RuntimeFrameSource {
  /// [l]'s entity, live in the bound slot of [s], or -1.
  int _entityOf(_LiveAgent l, SimStoreReader s) {
    if (l._entityAt != s.serial) {
      l
        .._entity = s.idOfKey(l._entry.key)
        .._entityAt = s.serial;
    }
    final id = l._entity, r = s.reader;
    return id >= 0 && r != null && r.slot >= 0 && r.isAlive(id) ? id : -1;
  }

  /// The world of attached agent [l] in scratch, as the sim made it with
  /// [AgentWorld.worldInto] into its entity's `Placement` of the bound slot.
  /// Returns false when its name has no live entity there or the entity is
  /// not attached.
  bool _storeWorld(_LiveAgent l) {
    final s = _store!;
    final id = _entityOf(l, s);
    if (id < 0) return false;
    final p = s.tables!.placement;
    if (!p.attached(id)) return false;
    final out = _worldScratch.storage;
    for (var k = 0; k < 16; k++) {
      out[k] = p.world(id, k);
    }
    l
      .._chain = _unknownChain
      .._attachedHeld = false;
    return true;
  }

  /// Fills [memo] with [l]'s keys from its entity's `Visibility` and from
  /// its property set in the property store's bound frame, when the
  /// visibility's version or one of the keys' records moved since its last
  /// read. Returns false when the name has no live entity or set there, and
  /// [memo] then reads the replica's keys.
  bool _storeKeys(_LiveAgent l, SliceAgent a, _Keyed memo) {
    final s = _store!, p = _props;
    final id = _entityOf(l, s);
    final vis = s.tables?.visibility;
    final set = id < 0 || vis == null ? -1 : vis.props(id);
    if (p == null || !p.live(set)) {
      if (memo.storeOf >= 0) {
        memo
          ..read = false
          ..storeOf = -1;
      }
      return false;
    }
    // Each key's record, its form and its value's words, or for the object
    // form a hash of its bytes: a key written again with the same value
    // reads as the same. A String's id can go to another String once no
    // record holds it, which the record's version tells apart.
    // alloc: once per agent
    final recs = memo.propsRecs ??= Int64List(_lookKeys.length * 5);
    var same =
        memo.read &&
        memo.storeOf == s.attaches &&
        memo.storeEntity == id &&
        vis!.version(id) <= memo.storeAt &&
        memo.propsOf == p.store;
    for (var k = 0; k < _lookKeys.length; k++) {
      final rec = p.get(set, _lookKeys[k]);
      var form = -1, a = 0, b = 0, v = 0;
      if (rec >= 0) {
        form = p.formAt(rec);
        if (form == 0) {
          a = p.bytesHash(rec);
        } else {
          a = p.bitsAt(rec, 0);
          b = p.bitsAt(rec, 1);
          v = p.versionAt(rec);
        }
      }
      final at = k * 5;
      if (recs[at] != rec ||
          recs[at + 1] != form ||
          recs[at + 2] != a ||
          recs[at + 3] != b ||
          recs[at + 4] != v) {
        same = false;
        recs[at] = rec;
        recs[at + 1] = form;
        recs[at + 2] = a;
        recs[at + 3] = b;
        recs[at + 4] = v;
      }
    }
    _walk.keyAsks++;
    if (same) return true;
    _walk.keyReads++;
    memo
      ..read = true
      ..storeOf = s.attaches
      ..storeEntity = id
      ..storeAt = s.reader!.frame
      ..propsOf = p.store
      ..visible = vis!.visible(id)
      ..facing = p.value(set, _lookKeys[0]) == true
      ..share = switch (p.value(set, _lookKeys[3])) {
        final String v when v.isNotEmpty => v,
        _ => null,
      };
    final made = _meshStemsOf(p, set, a, _slice.root);
    final had = memo.meshes;
    memo.meshes = had != null && RuntimeFrameSource._sameStems(had, made)
        ? had
        : made;
    return true;
  }
}

/// [a]'s mesh stems from its keys in [set] of [p]'s bound frame. A function
/// of its own: a closure in [_StoreReads._storeKeys] would make the context
/// of its captured variables at each call.
List<String> _meshStemsOf(PropsReader p, int set, SliceAgent a, String root) {
  // alloc: an agent whose mesh keys moved
  Object? keys(String n) => p.value(set, keyOf(n));
  return RuntimeFrameSource.meshStems(keys, a, root);
}

/// The keys that [_StoreReads._storeKeys] reads in the property store:
/// the facing flag, the mesh, the mesh list and the shared skeleton's agent.
final _lookKeys = [
  for (final k in const [
    'Camera Facing',
    'D3D Mesh',
    'D3D Mesh List',
    'Render Share Skeleton With Agent',
  ])
    keyOf(k),
];
