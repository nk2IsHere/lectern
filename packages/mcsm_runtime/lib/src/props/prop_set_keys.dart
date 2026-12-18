// A property set's internals: deep versions, replication notes, write
// targets, key walks and callback marks.
part of 'property_store.dart';

extension PropSetKeys on PropSet {
  // This set's and every descendant's deepVersion memo is stale. A clean
  // set's ancestors are clean (a memo is made after its parents' own), so
  // the walk down stops at a set that is dirty already.
  void _dirtyDeep() {
    if (_deepClean) {
      _deepClean = false;
      for (final c in _children) {
        c._dirtyDeep();
      }
    }
  }

  // A walk's answer holds until this set or an ancestor changes (every
  // write and every parent change bumps the set, which dirties it and its
  // descendants), so an agent whose chain didn't change answers without a
  // walk (perf, the UI's per-agent versions). A set whose walk was cut
  // short by a cycle memoizes nothing.
  int _deepVersion(int epoch, int clock) {
    if (_deepClean || _deepAt == clock) return _deepMemo;
    if (_visit == epoch) {
      PropSet._cuts++;
      return 0;
    }
    _visit = epoch;
    final cuts = PropSet._cuts;
    var v = version;
    for (final p in parents) {
      final pv = p._deepVersion(epoch, clock);
      if (pv > v) v = pv;
    }
    if (PropSet._cuts == cuts) {
      _deepAt = clock;
      _deepMemo = v;
      _deepClean = true;
    }
    return v;
  }

  void _ownContainer(int crc, String type, Object? value) {
    if (value is! List && value is! Map) return;
    if (!PropSet._containerPrefixes.any(type.startsWith)) return;
    PropSet._adopt(value!, [(this, crc, value)]);
  }

  /// The set a write of [crc] lands in: this one if it holds the key, else
  /// along the write targets.
  PropSet _target(int crc) {
    var s = this;
    for (var guard = 0; guard < 16; guard++) {
      final t = s.writeTarget;
      if (s._holds(crc) || t == null) return s;
      s = t;
    }
    return s;
  }

  void _writeLocal(int crc, String type, Object? value) {
    _putKey(crc, PropValue(type, value));
    _ownContainer(crc, type, value);
    store._touch(crc, this);
    _bump();
    _mark(crc);
  }

  // [keys] with parents, memoized; null on a parent cycle (the walk above
  // answers then).
  List<int>? _sortedKeys(int walk) {
    final v = deepVersion;
    if (_keysAt == v) return _keysMemo;
    if (_keysVisit == walk) return null;
    _keysVisit = walk;
    var out = _ownKeys.toList()..sort(PropSet._unsigned);
    for (final p in parents) {
      final pk = p._sortedKeys(walk);
      if (pk == null) return null;
      out = PropSet._mergeUnsigned(out, pk);
    }
    _keysAt = v;
    _keysMemo = out;
    return out;
  }

  PropSet? _ownerOf(int crc, Set<PropSet> seen) {
    if (!seen.add(this)) return null;
    if (_holds(crc)) return this;
    for (final p in parents) {
      final o = p._ownerOf(crc, seen);
      if (o != null) return o;
    }
    return null;
  }

  bool _inherits(PropSet p, int epoch) {
    if (identical(this, p)) return true;
    if (_visit == epoch) return false;
    _visit = epoch;
    final ps = parents;
    for (var i = 0; i < ps.length; i++) {
      if (ps[i]._inherits(p, epoch)) return true;
    }
    return false;
  }

  PropValue? _get(int crc, int epoch) {
    if (_visit == epoch) return null;
    _visit = epoch;
    // A parent that the backing reads in place keeps no values of its own.
    final b = store.backing;
    final e = b == null ? 0 : _backedIn(b);
    final v = e > 0 ? _backedOwn(b!, e, crc) : _ownValue(crc);
    if (v != null) {
      PropSet._foundIn = this;
      return v;
    }
    for (final p in parents) {
      final pv = p._get(crc, epoch);
      if (pv != null) return pv;
    }
    return null;
  }

  /// A write's mark: this set's record goes dirty and the set is queued;
  /// children that inherit the key (don't override it) are marked too.
  void _mark(int crc) {
    final r = _records[crc];
    if (r != null) {
      r.dirty = true;
      store._queue(this);
    }
    for (final c in _children) {
      if (!c._holds(crc)) c._mark(crc);
    }
  }
}

