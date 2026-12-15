part of 'runtime_frame_source.dart';

/// The reads of a frame source over a replica that reads the sim's store,
/// which take the worlds of attached agents and the keys of [_Keyed] from
/// the bound slot.
extension _StoreReads on RuntimeFrameSource {
  /// [l]'s entity, live in the bound slot of [s], or -1.
  int _entityOf(_LiveAgent l, SimStoreReader s) {
    if (l._entityAt != s.serial) {
      l
        .._entity = s.idOf(lowerName(l.name))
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

  /// Fills [memo] with [l]'s keys from its entity's `Visibility` and
  /// `LookState` of the bound slot, when their versions moved past the slot
  /// of its last read. Returns false when the name has no live entity there,
  /// and [memo] then reads the replica's keys.
  bool _storeKeys(_LiveAgent l, SliceAgent a, _Keyed memo) {
    final s = _store!;
    final id = _entityOf(l, s);
    if (id < 0) {
      if (memo.storeOf >= 0) {
        memo
          ..read = false
          ..storeOf = -1;
      }
      return false;
    }
    final t = s.tables!;
    final look = t.lookState, vis = t.visibility;
    final at = look.version(id) > vis.version(id)
        ? look.version(id)
        : vis.version(id);
    if (memo.read &&
        memo.storeOf == s.attaches &&
        memo.storeEntity == id &&
        at <= memo.storeAt) {
      return true;
    }
    final strings = s.strings;
    final share = look.share(id);
    memo
      ..read = true
      ..storeOf = s.attaches
      ..storeEntity = id
      ..storeAt = s.reader!.frame
      ..visible = vis.visible(id)
      ..facing = look.facing(id)
      ..share = share == 0 ? null : strings[share];
    final List<String> made;
    if (!look.meshSet(id) && !look.listSet(id)) {
      made = RuntimeFrameSource.meshStems(_noKeys, a, _slice.root);
    } else {
      final stems = _stemCache.scratch..clear();
      if (_meshStem(look.mesh(id), s) case final m?) stems.add(m);
      for (var i = 0; i < look.meshListLength(id); i++) {
        if (_meshStem(look.meshList(id, i), s) case final m?) stems.add(m);
      }
      final had = memo.meshes;
      if (had != null && RuntimeFrameSource._sameStems(had, stems)) return true;
      // alloc: meshes that changed
      made = List.of(stems);
    }
    final had = memo.meshes;
    memo.meshes = had != null && RuntimeFrameSource._sameStems(had, made)
        ? had
        : made;
    return true;
  }

  /// The mesh stem of a mesh key's value [m] in the store's form, which is a
  /// handle's file or a plain string that has the form of a file. Null for
  /// none.
  String? _meshStem(int m, SimStoreReader s) {
    if (m == 0) return null;
    final c = _stemCache, stems = c.stems;
    if (c.of != s.attaches) {
      c.of = s.attaches;
      stems.clear();
    }
    if (m < stems.length && !identical(stems[m], _noStem)) return stems[m];
    return _newStem(m, s);
  }

  // alloc-cold: a mesh value's first read in a store
  String? _newStem(int m, SimStoreReader s) {
    final stems = _stemCache.stems;
    while (stems.length <= m) {
      stems.add(_noStem);
    }
    final text = s.strings[m >> 1];
    final v = m & 1 != 0 ? {'file': text} : text;
    return stems[m] = RuntimeFrameSource._fileStem(v, _slice.root);
  }
}

/// The mesh stems of the store's mesh values by value, for the store that
/// [of] counts, and a list of stems while it is made.
final class _StemCache {
  // alloc: once per frame source
  final stems = <String?>[];
  int of = -1;
  // alloc: once per frame source
  final scratch = KeptList<String>();
}

/// [_StemCache.stems]' mark of a mesh value not read yet.
const _noStem = '\u0000';
