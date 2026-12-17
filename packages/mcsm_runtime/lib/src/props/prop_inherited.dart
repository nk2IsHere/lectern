// The answers of a property set's parents for keys that it lacks, with
// lookups that never box the key.
part of 'property_store.dart';

/// The values that a set's parents give for keys that the set lacks, with
/// null for a key that none of them has. The answers hold while the
/// store's structure clock and the count of snapshot reads are the ones
/// they were found at. A write or removal of a key in the set or an
/// ancestor forgets that key's answer ([PropSet._forget]).
final class _InheritedKeys {
  // alloc-cold: a set's first lookup of a key it lacks.
  _InheritedKeys();

  var _keys = Int64List(8);
  var _values = List<PropValue?>.filled(8, null);

  /// 1 for an entry whose answer holds, 0 for one forgotten since.
  var _known = Uint8List(8);

  /// Open addressing over the entries: entry index + 1, 0 for empty.
  var _index = Int32List(16);
  int _used = 0;
  int _struct = -1, _snaps = -1;

  /// Empties the answers unless they were found at [struct] and [snaps].
  @pragma('vm:prefer-inline')
  void hold(int struct, int snaps) {
    if (struct == _struct && snaps == _snaps) return;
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
    var slot = _keyHash(crc) & mask;
    while (true) {
      final e = index[slot];
      if (e == 0) return -1;
      if (keys[e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  @pragma('vm:prefer-inline')
  PropValue? at(int e) => _values[e];

  /// Whether entry [e]'s answer holds.
  @pragma('vm:prefer-inline')
  bool known(int e) => _known[e] != 0;

  /// Sets [crc]'s answer to [v], in its entry when it has one.
  void put(int crc, PropValue? v) {
    final had = find(crc);
    if (had >= 0) {
      _values[had] = v;
      _known[had] = 1;
      return;
    }
    if (_used == _keys.length) _grow();
    final e = _used++;
    _keys[e] = crc;
    _values[e] = v;
    _known[e] = 1;
    _place(crc, e);
  }

  /// Forgets [crc]'s answer.
  @pragma('vm:prefer-inline')
  void forget(int crc) {
    final e = find(crc);
    if (e >= 0) {
      _known[e] = 0;
      _values[e] = null;
    }
  }

  void _place(int crc, int e) {
    final index = _index, mask = index.length - 1;
    var slot = _keyHash(crc) & mask;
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
    _known = Uint8List(n)..setRange(0, _used, _known);
    _index = Int32List(n * 2);
    for (var e = 0; e < _used; e++) {
      _place(_keys[e], e);
    }
  }
}
