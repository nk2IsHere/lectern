// A property set's own keys over its records in the store of rows.
part of 'property_store.dart';

/// A set's own keys in insertion order. A key written again keeps its
/// place. A key removed and added again goes last. A removed key keeps its
/// record without a value until the set's next compaction. The reads take
/// the key unboxed and read the bound slot's pools in place. The sim reads
/// about 46,800 keys a frame in Beacon Town.
extension PropSetRows on PropSet {
  /// The record of [crc], a removed one included, or −1.
  @pragma('vm:prefer-inline')
  int _find(int crc) {
    final r = _rows;
    if (_gen != r.gen) _sync();
    final index = r.index, crcs = r.crc;
    final base = _idx, mask = _mask, rec = _rec;
    var slot = _keyHash(crc) & mask;
    while (true) {
      final e = index[base + slot];
      if (e == 0) return -1;
      if (crcs[rec + e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  /// The value of [crc] among the own keys. Null when the set lacks it.
  @pragma('vm:prefer-inline')
  PropValue? _ownValue(int crc) {
    final r = _rows;
    if (_gen != r.gen) _sync();
    final index = r.index, crcs = r.crc;
    final base = _idx, mask = _mask, rec = _rec;
    var slot = _keyHash(crc) & mask;
    while (true) {
      final e = index[base + slot];
      if (e == 0) return null;
      if (crcs[rec + e - 1] == crc) return r.values[rec + e - 1];
      slot = (slot + 1) & mask;
    }
  }

  /// Whether the set holds [crc] itself.
  @pragma('vm:prefer-inline')
  bool _holds(int crc) {
    final i = _find(crc);
    return i >= 0 && _rows.values[_rec + i] != null;
  }

  /// Reads the offsets of the set's ranges again after the store was made
  /// again.
  void _sync() {
    final r = _rows;
    _gen = r.gen;
    _fnd = r.foundOf(_e);
    _own = r.ownersOf(_e);
    _fx = r.foundSlotsOf(_e);
    _fmask = r.foundSlotCount(_e) - 1;
    _byt = _bcap == 0 ? 0 : r.bytesOf(_e);
    if (_cap == 0) {
      _idx = r.empty;
      return;
    }
    _rec = r.recordOf(_e);
    _inf = r.infoOf(_e);
    _wrd = r.wordsOf(_e);
    _idx = r.indexOf(_e);
  }

  /// Record [i]'s value, null for a removed one.
  @pragma('vm:prefer-inline')
  PropValue? _valueAt(int i) {
    final r = _rows;
    if (_gen != r.gen) _sync();
    return r.values[_rec + i];
  }

  /// Record [i]'s key.
  int _crcAt(int i) {
    final r = _rows;
    if (_gen != r.gen) _sync();
    return r.crc[_rec + i];
  }

  /// The own keys' count.
  int get _ownCount => _live;

  Iterable<int> get _ownKeys sync* {
    for (var i = 0; i < _used; i++) {
      if (_valueAt(i) != null) yield _crcAt(i);
    }
  }

  Iterable<PropValue> get _ownValues sync* {
    for (var i = 0; i < _used; i++) {
      if (_valueAt(i) case final v?) yield v;
    }
  }

  void _forEachOwn(void Function(int key, PropValue value) action) {
    for (var i = 0; i < _used; i++) {
      if (_valueAt(i) case final v?) action(_crcAt(i), v);
    }
  }

  /// Sets the own key [crc] to [v], last when the set lacks it. The
  /// value goes into the record's words as well.
  void _putKey(int crc, PropValue v) {
    var i = _find(crc);
    final r = _rows;
    final type = r.typeId(v.type), version = store.clock + 1;
    if (i >= 0 && r.values[_rec + i] != null) {
      // The new value's Strings are held before the old one's go.
      final old = r.info[_inf + i * _infoWords + 3];
      final w = _wrd + i * _wordsPer;
      final w0 = r.wordBits[w], w1 = r.wordBits[w + 1];
      if (old == _formObject && r.encodesBytes) _dropBytes(w);
      final form = _encode(r, w, crc, type, v);
      r.releaseIds(old, w0, w1);
      r.values[_rec + i] = v;
      r.write(_e, i, crc, type, version, _kindLive, form);
      return;
    }
    if (_cap == 0) {
      r.addRecords(_e, 4);
      _cap = 4;
      _mask = 7;
      _sync();
    } else if (_used == _cap) {
      _grow();
      // The rebuilt index has no removed records. [i] was a removed record.
      // The records moved.
      i = -1;
    }
    final e = _used++;
    r.resize(_e, _used);
    r.write(
      _e,
      e,
      crc,
      type,
      version,
      _kindLive,
      _encode(r, _wrd + e * _wordsPer, crc, type, v),
    );
    r.values[_rec + e] = v;
    _live++;
    // A removed record of the same key gives its index slot to the new one.
    _place(crc, e, replacing: i);
  }

  void _place(int crc, int e, {int replacing = -1}) {
    final index = _rows.index, base = _idx, mask = _mask;
    var slot = _keyHash(crc) & mask;
    while (true) {
      final at = index[base + slot];
      if (at == 0 || at - 1 == replacing) {
        _rows.place(_e, slot, e);
        return;
      }
      slot = (slot + 1) & mask;
    }
  }

  /// Makes room for one more record. The records are compacted when
  /// removals hold half of them, else the room doubles. The index is built
  /// again in both cases.
  // alloc-cold: a set grows by doubling
  void _grow() {
    final r = _rows;
    final n = _live < _used ~/ 2 ? _cap : _cap * 2;
    final crcs = Int64List(_live), infos = Uint32List(_live * _infoWords);
    final words = Int64List(_live * _wordsPer);
    final vals = List<PropValue?>.filled(_live, null);
    var j = 0;
    for (var i = 0; i < _used; i++) {
      final v = _valueAt(i);
      if (v == null) continue;
      crcs[j] = _crcAt(i);
      final at = _inf + i * _infoWords;
      for (var k = 0; k < _infoWords; k++) {
        infos[j * _infoWords + k] = r.info[at + k];
      }
      final w = _wrd + i * _wordsPer;
      words.setRange(j * _wordsPer, (j + 1) * _wordsPer, r.wordBits, w);
      vals[j++] = v;
    }
    r.values.fillRange(_rec, _rec + _used, null);
    r.reserve(_e, n, j, n * 2);
    _sync();
    _cap = n;
    _mask = n * 2 - 1;
    _used = j;
    for (var i = 0; i < j; i++) {
      final at = i * _infoWords;
      r.write(
        _e,
        i,
        crcs[i],
        infos[at],
        infos[at + 1],
        infos[at + 2],
        infos[at + 3],
      );
      r.values[_rec + i] = vals[i];
      _place(crcs[i], i);
    }
    r.wordBits.setRange(_wrd, _wrd + j * _wordsPer, words);
    r.stampWords(_e, _wrd, _wrd + j * _wordsPer);
  }

  /// Removes the own key [crc]. Returns its value, null when the set lacked
  /// it.
  PropValue? _dropKey(int crc) {
    final i = _find(crc);
    if (i < 0) return null;
    final r = _rows, v = r.values[_rec + i];
    if (v == null) return null;
    r.values[_rec + i] = null;
    final form = r.info[_inf + i * _infoWords + 3];
    if (form == _formObject && r.encodesBytes) {
      _dropBytes(_wrd + i * _wordsPer);
    }
    r.releaseWords(_wrd + i * _wordsPer, form);
    r.remove(_e, i, store.clock + 1);
    _live--;
    return v;
  }

  /// Removes every own key.
  void _clearKeys() {
    if (_used == 0) return;
    final r = _rows;
    if (_gen != r.gen) _sync();
    for (var i = 0; i < _used; i++) {
      r.releaseWords(_wrd + i * _wordsPer, r.info[_inf + i * _infoWords + 3]);
    }
    r.values.fillRange(_rec, _rec + _used, null);
    _used = _live = 0;
    _bused = _blive = 0;
    r.reserve(_e, _cap, 0, _cap * 2);
    _sync();
  }

  /// A value of the object form goes into the bytes at the next publish,
  /// as the frame left it: the game changes some in place after their
  /// write. Its words hold no bytes until then.
  void _bytesLater(_PropRows r, int at, int crc) {
    if (!r.encodesBytes) return;
    r.wordBits[at] = 0;
    r.wordBits[at + 1] = 0;
    r.stampWords(_e, at, at + 2);
    r.noteMutated(this, crc);
  }

  /// Writes [parents] into the rows as entities.
  void _writeParents() {
    final r = _rows, n = parents.length;
    r.resizeParents(_e, n);
    if (_gen != r.gen) _sync();
    final at = r.parentsOf(_e), ids = r.parentIds;
    for (var i = 0; i < n; i++) {
      ids[at + i] = parents[i]._e;
    }
    r.stampParents(_e, at, at + n);
  }

  /// [v] of type id [type] into the words at [at]. Its form.
  /// A value of the object form goes into the set's bytes
  /// ([PropSetBytes]).
  int _encode(_PropRows r, int at, int crc, int type, PropValue v) {
    if (r.containers[type]) {
      _bytesLater(r, at, crc);
      return _formObject;
    }
    final form = _encodeWords(r, at, v.value);
    r.stampWords(_e, at, at + _wordsPer);
    if (form == _formObject) _bytesLater(r, at, crc);
    if (_checkWords && form != _formObject) {
      final back = _decodeWords(form, r.wordBits, r.wordFloats, at, r.strings);
      if (!_sameValue(back, v.value)) {
        throw StateError(
          'the words of ${v.type} ${v.value} give back $back (form $form)',
        );
      }
    }
    return form;
  }
}

/// With `-DMCSM_PROP_WORDS_CHECK=true` every value written into the words
/// is read back and compared with the value, which a run of the routes
/// proves the forms with.
const _checkWords = bool.fromEnvironment('MCSM_PROP_WORDS_CHECK');
