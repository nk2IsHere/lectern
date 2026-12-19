// A check that the rows of the named sets hold what their Dart objects do.
part of 'property_store.dart';

extension PropStoreCheck on PropertyStore {
  /// The first named set whose rows differ from its Dart objects, as text,
  /// or null: a value against its words or its bytes, the parents against
  /// the parent entities and the write target against its entity. A test
  /// checks the rows of the bound slot with it.
  /// Right after a publish, compares the open slot with the slot just
  /// published from the first byte that a begin copies on, which the
  /// begin and the logged records made the same. Returns the first
  /// difference, or null.
  String? checkCopied() {
    final r = _rows, s = r._w.slot, from = r._log.latest;
    if (s < 0 || from < 0 || s == from) return null;
    final a = r._arenas[from], b = r._arenas[s];
    for (var i = r._w.layout.persistent >> 3; i < a.length; i++) {
      if (a[i] != b[i]) {
        return 'byte ${8 * i} of the arena: ${b[i]}, published ${a[i]}';
      }
    }
    return null;
  }

  /// Makes the next begin of each slot copy what the log holds whole, as a
  /// slot that a reader held longer than the log does, for a test.
  void forgetLog() => _rows._log.forgetAll();

  /// Lets [set]'s entity go as the finalizer of a set that is gone does,
  /// for a test that cannot make the collector run. [set] is not used
  /// after.
  void releaseRows(PropSet set) {
    _rows._gone.detach(set);
    _sets.remove(set.storeKey);
    _rows._release(set._e);
  }

  String? checkRows() {
    final r = _rows;
    for (final s in _sets.values) {
      if (s == null) continue;
      if (s._gen != r.gen) s._sync();
      for (var i = 0; i < s._used; i++) {
        final v = s._valueAt(i);
        if (v == null) continue;
        final form = r.info[s._inf + i * _infoWords + 3];
        final at = s._wrd + i * _wordsPer;
        if (form == _formObject && !r.encodesBytes) continue;
        if (form == _formObject) {
          final from = s._byt + r.wordBits[at];
          final back = _BytesIn(ByteData.sublistView(r.bytes), from).value();
          if (!_sameJson(back, v.value)) {
            return '${s.name}: key ${s._crcAt(i)} has ${v.value}, its bytes '
                'give $back';
          }
          continue;
        }
        final back = _decodeWords(
          form,
          r.wordBits,
          r.wordFloats,
          at,
          r.strings,
        );
        if (!_sameValue(back, v.value)) {
          return '${s.name}: key ${s._crcAt(i)} has ${v.value}, its words '
              'give $back';
        }
      }
      final n = r.parentCount(s._e), at = r.parentsOf(s._e);
      if (n != s.parents.length) {
        return '${s.name}: ${s.parents.length} parents, $n in its row';
      }
      for (var i = 0; i < n; i++) {
        if (r.parentIds[at + i] != s.parents[i]._e) {
          return '${s.name}: parent $i is ${s.parents[i].name}, entity '
              '${r.parentIds[at + i]} in its row';
        }
      }
      final t = s._writeTarget;
      if (r._t.props.target(s._e) != (t == null ? 0 : t._e + 1)) {
        return '${s.name}: write target ${t?.name}, entity '
            '${r._t.props.target(s._e) - 1} in its row';
      }
    }
    return null;
  }
}

/// [a] and [b] hold the same values, lists and maps compared by their
/// elements and a value of another class as null.
bool _sameJson(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    // alloc: a comparison of the checks, not of a frame
    for (final MapEntry(:key, :value) in a.entries) {
      if (!b.containsKey(key) || !_sameJson(value, b[key])) return false;
    }
    return true;
  }
  if (a == null || b == null) return _plain(a) == _plain(b);
  return a == b || a is double && b is double && a.isNaN && b.isNaN;
}

/// [v], or null for a value of a class that has no bytes.
Object? _plain(Object? v) =>
    v is bool || v is num || v is String || v is List || v is Map ? v : null;
