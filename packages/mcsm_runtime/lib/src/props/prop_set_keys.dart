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

  void _enqueue() {
    if (_queued || _local) return;
    _queued = true;
    store._dirty.add(this);
  }

  void _ownContainer(int crc, String type, Object? value) {
    if (value is! List && value is! Map) return;
    if (!PropSet._containerPrefixes.any(type.startsWith)) return;
    PropSet._adopt(value!, [(this, crc, value)]);
  }

  void _noteKey(int crc) {
    if (!store._tracking || _all) return;
    // In the set's own typed list, each key once (perf: a set and a boxed
    // key per write of a tracked set a frame).
    var list = _dirtyList;
    final n = _dirtyN;
    if (list == null) {
      list = _dirtyList = Int64List(4);
    } else {
      for (var i = 0; i < n; i++) {
        if (list[i] == crc) {
          _enqueue();
          return;
        }
      }
      if (n == list.length) {
        list = _dirtyList = Int64List(n * 2)..setRange(0, n, list);
      }
    }
    list[n] = crc;
    _dirtyN = n + 1;
    _enqueue();
  }

  void _noteInsert(int crc) {
    if (!store._tracking || _all) return;
    (_insertedKeys ??= {}).add(crc);
  }

  void _noteStruct() {
    if (!store._tracking) return;
    _struct = true;
    _enqueue();
  }

  void _noteAll() {
    _all = true;
    _struct = true;
    _dirtyN = 0;
    _enqueue();
  }

  /// The set's change for the delta, its keys written into [out].
  PropSetChange _change(_DeltaOut out) {
    final full = _all || !_sent;
    final parentIds = full || _struct
        ? [for (final p in parents) store._ref(p)]
        : null;
    final target = full || _struct
        ? (_writeTarget == null ? 0 : store._ref(_writeTarget!))
        : null;
    final first = out.n, firstKey = out.keys;
    int? tail;
    if (full) {
      for (var i = 0; i < _used; i++) {
        if (_valueAt(i) != null) out.record(this, i);
      }
    } else {
      final dirtyN = _dirtyN;
      final dirty = _dirtyList ?? _noKeys;
      final inserted = _insertedKeys;
      if (inserted == null) {
        for (var i = 0; i < dirtyN; i++) {
          out.key(this, dirty[i]);
        }
      } else {
        // The keys inserted since the last delta and still here go last, in
        // the set's order: the replica moves them to its end, so a key added
        // again after a removal keeps the game's position.
        for (var i = 0; i < dirtyN; i++) {
          final k = dirty[i];
          if (!inserted.contains(k) || !_holds(k)) out.key(this, k);
        }
        tail = out.keys - firstKey;
        for (var i = 0; i < _used; i++) {
          if (_valueAt(i) != null && inserted.contains(_crcAt(i))) {
            out.record(this, i);
          }
        }
      }
    }
    // alloc: a set changed in the frame, about 20 a frame
    final c = PropSetChange(
      id,
      storeKey,
      name,
      full: full,
      flags: full || _struct ? _flags : null,
      parents: parentIds,
      writeTarget: target,
      first: first,
      count: out.keys - firstKey,
      tail: tail,
    );
    _sent = true;
    _queued = _all = _struct = false;
    _dirtyN = 0;
    _insertedKeys = null;
    return c;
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
    if (!_holds(crc)) _noteInsert(crc);
    _putKey(crc, PropValue(type, value));
    _ownContainer(crc, type, value);
    store._touch(crc, this);
    _noteKey(crc);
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
    final v = e > 0 ? b!.ownPropValue(e, crc) : _ownValue(crc);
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

final _noKeys = Int64List(0);
