// A property set's snapshot state.
part of 'property_store.dart';

/// The snapshot's flags bit for [PropSet._local] (the game's flags are 32
/// bits).
const _localBit = 1 << 40;

extension PropSetSnap on PropSet {
  /// A snapshot of the set: flags, own keys in order, parents, write
  /// target, version, children, key-callback records, and its memo of the
  /// deep version. (Walk marks and replication state start fresh.)
  void snapWrite(SnapWriter w) {
    // A pristine set with an origin: the reader keeps its own copy's keys,
    // parents and records (the version and memo only).
    final pristine = !snapDirty && snapOrigin != null;
    w.boolean(pristine);
    if (pristine) {
      w
        ..int_(version)
        ..boolean(_deepClean)
        ..int_(_deepAt)
        ..int_(_deepMemo);
      return;
    }
    // [_local] rides in the flags' word above the game's 32 bits, so
    // snapshots written before it read as not local (as their sets were).
    w.int_(_local ? _flags | _localBit : _flags);
    // Named by its entry only when every container value is that entry's
    // own (a copied scene's entry can share one with another's: written,
    // it stays one object on both sides).
    final from = snapKeysFrom;
    final named = from != null && _keysOwnedBy(from);
    w
      ..ref(from)
      ..boolean(named);
    // As a map of the keys to the values, the bytes of `w.map`.
    if (!named) {
      w.uint(_ownCount);
      _forEachOwn((k, v) {
        w.int_(k);
        _writeValue(w, v);
      });
    }
    w.list(parents, w.ref);
    w.ref(_writeTarget);
    w.int_(version);
    if (_children.length < snapChildrenBase) {
      throw SnapError('$name lost children it was built with');
    }
    w.uint(snapChildrenBase);
    w.list(_children.sublist(snapChildrenBase), w.ref);
    w.map(_records, w.int_, (rec) {
      w.values(rec.fns);
      w.boolean(rec.dirty);
    });
    w.boolean(_deepClean);
    w.int_(_deepAt);
    w.int_(_deepMemo);
    w.value(snapOrigin != null);
  }

  /// Writes [v]. A container that holds the key of another object's weak
  /// entry ([PropertyStore.snapWritesValue]) is written whole, without
  /// origins, which gives each container in it an id.
  void _writeValue(SnapWriter w, PropValue v) {
    final x = v.value;
    if ((x is Map || x is List) && (store.snapWritesValue?.call(x!) ?? false)) {
      w.noOrigins(() => w.ref(v));
    } else {
      w.ref(v);
    }
  }

  bool _keysOwnedBy(SliceAgent a) {
    for (final v in _ownValues) {
      final x = v.value;
      if (x is! List && x is! Map) continue;
      if (store.snapWritesValue?.call(x!) ?? false) return false;
      if (manifestValueOrigin(x!) case (
        final owner,
        _,
        _,
        _,
      ) when identical(owner, a)) {
        continue;
      }
      return false;
    }
    return true;
  }

  void snapRead(SnapReader r) {
    PropSet._snapReads++;
    store._keyMarks?.markAll();
    if (r.boolean()) {
      version = r.int_();
      _deepClean = r.boolean();
      _deepAt = r.int_();
      _deepMemo = r.int_();
      return;
    }
    final flags = r.int_();
    _local = flags & _localBit != 0;
    _flags = flags & ~_localBit;
    final from = snapKeysFrom = r.ref<SliceAgent?>();
    _clearKeys();
    if (r.boolean()) {
      for (final (k, v) in manifestAgentKeys(from!.json)) {
        _putKey(k, v);
      }
    } else {
      // The bytes of `r.mapInto`.
      final n = r.uint();
      for (var i = 0; i < n; i++) {
        final k = r.int_();
        _putKey(k, r.ref<PropValue>());
      }
    }
    // Container values know their owning keys again (an in-place change
    // marks them for the replica's next delta).
    _forEachOwn((k, v) => _ownContainer(k, v.type, v.value));
    r.listInto(parents, r.ref<PropSet>);
    _writeTarget = r.ref<PropSet?>();
    version = r.int_();
    final base = r.uint();
    if (_children.length < base) {
      throw SnapError('$name has ${_children.length} children, not $base');
    }
    _children.length = base;
    _children.addAll(r.list(r.ref<PropSet>));
    r.mapInto(_records, r.int_, () {
      final rec = _Record();
      rec.fns.addAll(r.values().cast<Object>());
      rec.dirty = r.boolean();
      return rec;
    });
    _deepClean = r.boolean();
    _deepAt = r.int_();
    _deepMemo = r.int_();
    _visit = 0;
    _keysMemo = null;
    _keysAt = -1;
    _keysVisit = 0;
    _queued = _sent = _all = _struct = false;
    _dirtyN = 0;
    _insertedKeys = null;
    // Containers held by the keys know their owners again (a change in
    // place reaches a replica).
    _forEachOwn((crc, v) => _ownContainer(crc, v.type, v.value));
    snapDirty = true;
    snapOrigin = r.value() == true ? snapOrigin : null;
  }
}
