import 'dart:typed_data';

import 'symbol.dart';

/// Property keys numbered 0 to n in the isolate, in the order of first
/// sight, with each key's Symbol in a column. Lua, the files and the
/// snapshots keep the Symbols. The numbers do not leave the isolate.
abstract final class PropKeys {
  static var _crcs = Int64List(512);

  /// Open addressing over the keys: key + 1, 0 for empty.
  static var _index = Int32List(1024);
  static int _n = 0;
  static final _named = <String, int>{};

  /// The count of keys numbered so far.
  static int get length => _n;

  /// The Symbol of [key].
  static int crcOf(int key) => _crcs[key];

  /// The key of Symbol [crc], numbered on first sight.
  @pragma('vm:prefer-inline')
  static int of(int crc) {
    final index = _index, crcs = _crcs;
    final mask = index.length - 1;
    var slot = _hash(crc) & mask;
    while (true) {
      final e = index[slot];
      if (e == 0) return _add(crc, slot);
      if (crcs[e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  /// The key of a key name or of 16 lower-case hex digits, as the property
  /// views read it, numbered on first sight.
  static int named(String name) => _named[name] ??= of(_symbolOfKey(name));

  // alloc-cold: a key name's first number.
  static int _symbolOfKey(String name) {
    if (name.length == 16) {
      var hex = true;
      for (var i = 0; i < 16 && hex; i++) {
        final c = name.codeUnitAt(i);
        hex = (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66);
      }
      if (hex) {
        return (int.parse(name.substring(0, 8), radix: 16) << 32) |
            int.parse(name.substring(8), radix: 16);
      }
    }
    return symbolKey(name);
  }

  @pragma('vm:prefer-inline')
  static int _hash(int crc) => (crc ^ (crc >>> 29) ^ (crc >>> 47)) & 0x3fffffff;

  // alloc-cold: a key's first sight in the isolate.
  static int _add(int crc, int slot) {
    final key = _n++;
    if (key == _crcs.length) {
      _crcs = Int64List(key * 2)..setRange(0, key, _crcs);
    }
    _crcs[key] = crc;
    if (_n * 2 > _index.length) {
      _index = Int32List(_index.length * 2);
      final mask = _index.length - 1;
      for (var k = 0; k < _n; k++) {
        var s = _hash(_crcs[k]) & mask;
        while (_index[s] != 0) {
          s = (s + 1) & mask;
        }
        _index[s] = k + 1;
      }
    } else {
      _index[slot] = key + 1;
    }
    return key;
  }
}

/// The changes of the property keys of one store. Each write or removal of
/// a key in any set moves [tick] and gives the key that tick as its mark.
/// A change that may move every key's value, such as a parent added to a
/// set or a snapshot read, raises the marks of all keys to its tick.
///
/// A reader that read a key's value at [tick] T gets the same value again
/// while [markOf] the key stays at or below T.
final class KeyMarks {
  // alloc-cold: once per store, at the first reader.
  KeyMarks();

  var _marks = Int64List(512);
  int _tick = 1, _floor = 1;

  /// The tick of the latest change.
  int get tick => _tick;

  /// The tick of the latest change that may have moved [key]'s value in
  /// any set.
  @pragma('vm:prefer-inline')
  int markOf(int key) {
    final m = _marks;
    final v = key < m.length ? m[key] : 0;
    return v > _floor ? v : _floor;
  }

  /// Marks a write or removal of the key of Symbol [crc].
  @pragma('vm:prefer-inline')
  void mark(int crc) {
    final key = PropKeys.of(crc);
    if (key >= _marks.length) _grow(key);
    _marks[key] = ++_tick;
  }

  /// Marks a change that may move the value of every key.
  void markAll() => _floor = ++_tick;

  // alloc-cold: more keys than the marks held.
  void _grow(int key) {
    var n = _marks.length * 2;
    while (n <= key) {
      n *= 2;
    }
    _marks = Int64List(n)..setRange(0, _marks.length, _marks);
  }
}
