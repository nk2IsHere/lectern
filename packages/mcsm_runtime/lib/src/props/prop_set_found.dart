// The answers of a property set's parents for keys that it lacks, as rows
// of the set's entity.
part of 'property_store.dart';

/// The answers hold while the store's structure clock and its count of
/// snapshot reads are the ones they were found at. A write or removal of a
/// key in the set or an ancestor forgets that key's answer
/// ([PropSet._forget]). The value of an answer is in the store's table of
/// found values, and its owner in the rows.
extension PropSetFound on PropSet {
  /// Empties the answers unless they were found at [struct] and [snaps].
  @pragma('vm:prefer-inline')
  void _holdFound(int struct, int snaps) {
    final t = _rows._t.props;
    if (t.foundStruct(_e) == struct && t.foundSnaps(_e) == snaps) return;
    t
      ..setFoundStruct(_e, struct.toDouble())
      ..setFoundSnaps(_e, snaps);
    final r = _rows, n = r.foundCount(_e);
    if (n == 0) return;
    r.census?.foundClears++;
    r.foundSlots.fillRange(_fx, _fx + _fmask + 1, 0);
    r.stampHash(_e, _fx, _fx + _fmask + 1);
    r.found.fillRange(_fnd, _fnd + n, null);
    r.resizeFound(_e, 0);
  }

  /// [crc]'s answer, or −1.
  @pragma('vm:prefer-inline')
  int _findAnswer(int crc) {
    final mask = _fmask;
    if (mask < 0) return -1;
    final r = _rows, slots = r.foundSlots, crcs = r.foundCrc;
    final base = _fx, at = _fnd;
    var slot = _keyHash(crc) & mask;
    while (true) {
      final e = slots[base + slot];
      if (e == 0) return -1;
      if (crcs[at + e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  /// Sets [crc]'s answer [a] (−1 for a new one) to [v], held by [owner].
  void _putAnswer(int crc, int a, PropSet? owner, PropValue? v) {
    final r = _rows, o = owner == null ? 0 : owner._e + 1;
    if (a >= 0) {
      r.foundOwner[_own + a] = o;
      r.stampOwners(_e, _own + a, _own + a + 1);
      r.found[_fnd + a] = v;
      return;
    }
    var n = r.foundCount(_e);
    if (n == (_fmask + 1) >> 1) _growFound(n);
    n = r.foundCount(_e);
    r.resizeFound(_e, n + 1);
    r.writeFound(_e, n, crc, o);
    r.found[_fnd + n] = v;
    _placeAnswer(crc, n);
  }

  void _placeAnswer(int crc, int a) {
    final slots = _rows.foundSlots, base = _fx, mask = _fmask;
    var slot = _keyHash(crc) & mask;
    while (slots[base + slot] != 0) {
      slot = (slot + 1) & mask;
    }
    slots[base + slot] = a + 1;
    _rows.stampHash(_e, base + slot, base + slot + 1);
  }

  /// Doubles the room of the [n] answers and builds their index again.
  // alloc-cold: a set asked for more inherited keys than before
  void _growFound(int n) {
    final r = _rows, cap = n == 0 ? 8 : n * 2;
    // alloc: the answers' values while their range moves
    final values = r.found.sublist(_fnd, _fnd + n);
    r.found.fillRange(_fnd, _fnd + n, null);
    r.reserveFound(_e, cap, n, cap * 2);
    _sync();
    r.found.setRange(_fnd, _fnd + n, values);
    for (var a = 0; a < n; a++) {
      _placeAnswer(r.foundCrc[_fnd + a], a);
    }
  }

  /// Forgets [crc]'s answer.
  @pragma('vm:prefer-inline')
  void _forgetAnswer(int crc) {
    if (_gen != _rows.gen) _sync();
    final a = _findAnswer(crc);
    if (a < 0) return;
    _rows.foundOwner[_own + a] = -1;
    _rows.stampOwners(_e, _own + a, _own + a + 1);
    _rows.found[_fnd + a] = null;
  }
}
