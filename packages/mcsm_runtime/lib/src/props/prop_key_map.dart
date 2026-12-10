// A property set's own keys: a map by crc64 in insertion order, with
// lookups that never box the key.
part of 'property_store.dart';

/// [PropSet]'s keys by crc64, in insertion order as a [LinkedHashMap] keeps
/// them (a key written again keeps its place, one removed and added again
/// goes last). [keyValue] and the others take the key unboxed: most crc64
/// values don't fit a small integer, and a lookup in a `Map<int, …>` boxed
/// the key (perf: the largest allocation left in the sim, a box per set
/// walked). The lookups are inlined: AOT still passed the key to this
/// class's methods boxed (a Mint per lookup in the release player).
final class _KeyMap extends MapBase<int, PropValue> {
  /// The entries in insertion order; a removed one keeps its place with a
  /// null value until the next compaction.
  var _keys = Int64List(8);
  var _values = List<PropValue?>.filled(8, null);
  int _used = 0, _live = 0;

  /// Open addressing over the entries: entry index + 1, 0 for empty.
  var _index = Int32List(16);

  /// The value of [crc]; null when the set lacks it.
  @pragma('vm:prefer-inline')
  PropValue? keyValue(int crc) {
    final i = _find(crc);
    return i < 0 ? null : _values[i];
  }

  /// Whether the set has [crc].
  @pragma('vm:prefer-inline')
  bool keyHeld(int crc) {
    final i = _find(crc);
    return i >= 0 && _values[i] != null;
  }

  /// [crc]'s entry index (removed entries included), or −1.
  @pragma('vm:prefer-inline')
  int _find(int crc) {
    final index = _index, keys = _keys;
    final mask = index.length - 1;
    var slot = _hash(crc) & mask;
    while (true) {
      final e = index[slot];
      if (e == 0) return -1;
      if (keys[e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  @pragma('vm:prefer-inline')
  static int _hash(int crc) => (crc ^ (crc >>> 29) ^ (crc >>> 47)) & 0x3fffffff;

  void keyPut(int crc, PropValue v) {
    var i = _find(crc);
    if (i >= 0 && _values[i] != null) {
      _values[i] = v;
      return;
    }
    if (_used == _keys.length) {
      _grow();
      // The rebuilt index has no removed entries; [i] named one, and the
      // entries moved.
      i = -1;
    }
    final e = _used++;
    _keys[e] = crc;
    _values[e] = v;
    _live++;
    // A removed entry of the same key gives its index slot to the new one.
    _place(crc, e, replacing: i);
  }

  void _place(int crc, int e, {int replacing = -1}) {
    final index = _index, mask = index.length - 1;
    var slot = _hash(crc) & mask;
    while (true) {
      final at = index[slot];
      if (at == 0 || at - 1 == replacing) {
        index[slot] = e + 1;
        return;
      }
      slot = (slot + 1) & mask;
    }
  }

  /// Room for one more entry: compacted when removals hold half the
  /// entries, else twice the size; the index rebuilt either way.
  void _grow() {
    final n = _live < _used ~/ 2 ? _keys.length : _keys.length * 2;
    final keys = Int64List(n), values = List<PropValue?>.filled(n, null);
    var j = 0;
    for (var i = 0; i < _used; i++) {
      final v = _values[i];
      if (v == null) continue;
      keys[j] = _keys[i];
      values[j++] = v;
    }
    _keys = keys;
    _values = values;
    _used = j;
    _reindex();
  }

  void _reindex() {
    _index = Int32List(_keys.length * 2);
    for (var i = 0; i < _used; i++) {
      if (_values[i] != null) _place(_keys[i], i);
    }
  }

  PropValue? keyDrop(int crc) {
    final i = _find(crc);
    if (i < 0) return null;
    final v = _values[i];
    if (v == null) return null;
    _values[i] = null;
    _live--;
    return v;
  }

  @override
  PropValue? operator [](Object? key) => key is int ? keyValue(key) : null;

  @override
  void operator []=(int key, PropValue value) => keyPut(key, value);

  @override
  bool containsKey(Object? key) => key is int && keyHeld(key);

  @override
  PropValue? remove(Object? key) => key is int ? keyDrop(key) : null;

  @override
  void clear() {
    _keys = Int64List(8);
    _values = List<PropValue?>.filled(8, null);
    _used = _live = 0;
    _index = Int32List(16);
  }

  @override
  int get length => _live;

  @override
  bool get isEmpty => _live == 0;

  @override
  bool get isNotEmpty => _live != 0;

  @override
  Iterable<int> get keys sync* {
    for (var i = 0; i < _used; i++) {
      if (_values[i] != null) yield _keys[i];
    }
  }

  @override
  Iterable<PropValue> get values sync* {
    for (var i = 0; i < _used; i++) {
      if (_values[i] case final v?) yield v;
    }
  }

  @override
  void forEach(void Function(int key, PropValue value) action) {
    for (var i = 0; i < _used; i++) {
      if (_values[i] case final v?) action(_keys[i], v);
    }
  }
}

/// The values that a set's parents give for keys that the set lacks, with
/// null for a key that none of them has. The answers hold while the
/// parents' deep version, the store's structure clock and the count of
/// snapshot reads are the ones they were found at.
final class _InheritedKeys {
  // alloc-cold: a set's first lookup of a key it lacks.
  _InheritedKeys();

  var _keys = Int64List(8);
  var _values = List<PropValue?>.filled(8, null);

  /// Open addressing over the entries: entry index + 1, 0 for empty.
  var _index = Int32List(16);
  int _used = 0;
  int _version = -1, _struct = -1, _snaps = -1;

  /// Empties the answers unless they were found at [version], [struct] and
  /// [snaps].
  @pragma('vm:prefer-inline')
  void hold(int version, int struct, int snaps) {
    if (version == _version && struct == _struct && snaps == _snaps) return;
    _version = version;
    _struct = struct;
    _snaps = snaps;
    if (_used == 0) return;
    _index.fillRange(0, _index.length, 0);
    _values.fillRange(0, _used, null);
    _used = 0;
  }

  /// [crc]'s entry, or −1.
  @pragma('vm:prefer-inline')
  int find(int crc) {
    final index = _index, keys = _keys;
    final mask = index.length - 1;
    var slot = _KeyMap._hash(crc) & mask;
    while (true) {
      final e = index[slot];
      if (e == 0) return -1;
      if (keys[e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  @pragma('vm:prefer-inline')
  PropValue? at(int e) => _values[e];

  void put(int crc, PropValue? v) {
    if (_used == _keys.length) _grow();
    final e = _used++;
    _keys[e] = crc;
    _values[e] = v;
    _place(crc, e);
  }

  void _place(int crc, int e) {
    final index = _index, mask = index.length - 1;
    var slot = _KeyMap._hash(crc) & mask;
    while (index[slot] != 0) {
      slot = (slot + 1) & mask;
    }
    index[slot] = e + 1;
  }

  // alloc-cold: a set asked for more inherited keys than before.
  void _grow() {
    final n = _keys.length * 2;
    _keys = Int64List(n)..setRange(0, _used, _keys);
    _values = List<PropValue?>.filled(n, null)..setRange(0, _used, _values);
    _index = Int32List(n * 2);
    for (var e = 0; e < _used; e++) {
      _place(_keys[e], e);
    }
  }
}
