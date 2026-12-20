// A property set's snapshot state.
part of 'property_store.dart';

/// The snapshot's flags bit for [PropSet._local] (the game's flags are 32
/// bits).
const _localBit = 1 << 40;

/// True for the forms that a snapshot writes as their values: a bool, an
/// int, a double and a String.
bool _snapByValue(int form) {
  final f = form & 0xFF;
  return f >= _formBool && f <= _formString;
}

extension PropSetSnap on PropSet {
  /// The flags, the version and the memo of the deep version as the set's
  /// row holds them, for a comparison of two sessions.
  (int, int, bool, int, int) get rowState =>
      (_flags, version, _deepClean, _deepAt, _deepMemo);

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
    // Each key with its value by the form of its words.
    if (!named) {
      w.uint(_ownCount);
      for (var i = 0; i < _used; i++) {
        final v = _valueAt(i);
        if (v == null) continue;
        w.int_(_crcAt(i));
        _writeRecord(w, i, v);
      }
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

  /// Writes record [i]'s value [v] as its form and then a bool, an int, a
  /// double or a String as its type name and the value from the words. A
  /// value of another form is a list or a map, which two keys or a manifest
  /// can share, and goes as a reference.
  void _writeRecord(SnapWriter w, int i, PropValue v) {
    final r = _rows;
    final form = r.info[_inf + i * _infoWords + 3];
    w.uint(form);
    if (!_snapByValue(form)) {
      _writeValue(w, v);
      return;
    }
    w.str(v.type);
    final at = _wrd + i * _wordsPer;
    final bits = r.wordBits, floats = r.wordFloats, strings = r.strings;
    switch (form & 0xFF) {
      case _formBool:
        w.boolean(bits[at] != 0);
      case _formInt:
        w.int_(bits[at]);
      case _formDouble:
        w.f64(floats[at]);
      case _formString:
        w.str(strings[bits[at]]!);
    }
  }

  /// A value that [_writeRecord] wrote.
  PropValue _readRecord(SnapReader r) {
    final form = r.uint();
    if (!_snapByValue(form)) return r.ref<PropValue>();
    final type = r.str();
    final Object? value;
    switch (form & 0xFF) {
      case _formBool:
        value = r.boolean();
      case _formInt:
        value = r.int_();
      case _formDouble:
        value = r.f64();
      case _formString:
        value = r.str();
      default:
        throw SnapError('$name has a key of form $form');
    }
    return PropValue(type, value);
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
    edits++;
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
      final n = r.uint();
      for (var i = 0; i < n; i++) {
        final k = r.int_();
        _putKey(k, _readRecord(r));
      }
    }
    // Container values know their owning keys again (an in-place change
    // marks them for the replica's next delta).
    _forEachOwn((k, v) => _ownContainer(k, v.type, v.value));
    r.listInto(parents, r.ref<PropSet>);
    _writeParents();
    _setTarget(r.ref<PropSet?>());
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
