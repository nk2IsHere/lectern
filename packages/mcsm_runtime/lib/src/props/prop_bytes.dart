// The values of the object form as bytes in the property store's own store,
// which the store's readers on other isolates decode.
part of 'property_store.dart';

/// The tags of the encoded form: a tag byte, then the value. A String has
/// its length and its UTF-16 code units, a list its length and its
/// elements, a map its length and its keys and values, and a typed list its
/// length and its elements. A value of another class has no bytes and
/// reads back as null.
const _tagNull = 0,
    _tagFalse = 1,
    _tagTrue = 2,
    _tagInt = 3,
    _tagDouble = 4,
    _tagString = 5,
    _tagList = 6,
    _tagMap = 7,
    _tagFloat32s = 8,
    _tagFloat64s = 9,
    _tagInt32s = 10,
    _tagUint8s = 11,
    _tagOther = 12;

/// The encoder's kept buffer, which grows to the largest value encoded.
final class _BytesOut {
  var buf = Uint8List(256);
  late var data = ByteData.sublistView(buf);
  int n = 0;

  @pragma('vm:prefer-inline')
  void _room(int k) {
    if (n + k > buf.length) _grow(n + k);
  }

  // alloc-cold: a value larger than any encoded before
  void _grow(int need) {
    var size = buf.length * 2;
    while (size < need) {
      size *= 2;
    }
    buf = Uint8List(size)..setRange(0, n, buf);
    data = ByteData.sublistView(buf);
  }

  void _u8(int v) {
    _room(1);
    buf[n++] = v;
  }

  void _u32(int v) {
    _room(4);
    data.setUint32(n, v, Endian.little);
    n += 4;
  }

  /// Encodes [v] after the bytes so far.
  void value(Object? v) {
    switch (v) {
      case null:
        _u8(_tagNull);
      case bool():
        _u8(v ? _tagTrue : _tagFalse);
      case int():
        _u8(_tagInt);
        _room(8);
        data.setInt64(n, v, Endian.little);
        n += 8;
      case double():
        _u8(_tagDouble);
        _room(8);
        data.setFloat64(n, v, Endian.little);
        n += 8;
      case String():
        _u8(_tagString);
        _string(v);
      case Float32List():
        _u8(_tagFloat32s);
        _u32(v.length);
        _room(v.length * 4);
        for (var i = 0; i < v.length; i++) {
          data.setFloat32(n + i * 4, v[i], Endian.little);
        }
        n += v.length * 4;
      case Float64List():
        _u8(_tagFloat64s);
        _u32(v.length);
        _room(v.length * 8);
        for (var i = 0; i < v.length; i++) {
          data.setFloat64(n + i * 8, v[i], Endian.little);
        }
        n += v.length * 8;
      case Int32List():
        _u8(_tagInt32s);
        _u32(v.length);
        _room(v.length * 4);
        for (var i = 0; i < v.length; i++) {
          data.setInt32(n + i * 4, v[i], Endian.little);
        }
        n += v.length * 4;
      case Uint8List():
        _u8(_tagUint8s);
        _u32(v.length);
        _room(v.length);
        buf.setRange(n, n + v.length, v);
        n += v.length;
      case List():
        _u8(_tagList);
        _u32(v.length);
        for (var i = 0; i < v.length; i++) {
          value(v[i]);
        }
      case Map():
        _u8(_tagMap);
        _u32(v.length);
        v.forEach(_entry);
      default:
        _u8(_tagOther);
    }
  }

  late final _entry = _pair;
  void _pair(Object? k, Object? v) {
    value(k);
    value(v);
  }

  void _string(String s) {
    _u32(s.length);
    _room(s.length * 2);
    for (var i = 0; i < s.length; i++) {
      data.setUint16(n + i * 2, s.codeUnitAt(i), Endian.little);
    }
    n += s.length * 2;
  }
}

/// A cursor over encoded bytes, which gives the values back.
final class _BytesIn {
  _BytesIn(this.data, this.at);

  final ByteData data;
  int at;

  int _u32() {
    final v = data.getUint32(at, Endian.little);
    at += 4;
    return v;
  }

  /// The value at the cursor, which moves past it.
  // alloc: a value of the object form given back to a reader
  Object? value() {
    final tag = data.getUint8(at++);
    switch (tag) {
      case _tagNull || _tagOther:
        return null;
      case _tagFalse:
        return false;
      case _tagTrue:
        return true;
      case _tagInt:
        at += 8;
        return data.getInt64(at - 8, Endian.little);
      case _tagDouble:
        at += 8;
        // alloc: a decoded value, at a reader's ask
        return data.getFloat64(at - 8, Endian.little);
      case _tagString:
        final n = _u32();
        // alloc: a decoded value, at a reader's ask
        final units = Uint16List(n);
        for (var i = 0; i < n; i++) {
          units[i] = data.getUint16(at + i * 2, Endian.little);
        }
        at += n * 2;
        // alloc: a decoded value, at a reader's ask
        return String.fromCharCodes(units);
      case _tagFloat32s:
        // alloc: a decoded value, at a reader's ask
        final n = _u32(), out = Float32List(n);
        for (var i = 0; i < n; i++) {
          out[i] = data.getFloat32(at + i * 4, Endian.little);
        }
        at += n * 4;
        return out;
      case _tagFloat64s:
        // alloc: a decoded value, at a reader's ask
        final n = _u32(), out = Float64List(n);
        for (var i = 0; i < n; i++) {
          out[i] = data.getFloat64(at + i * 8, Endian.little);
        }
        at += n * 8;
        return out;
      case _tagInt32s:
        // alloc: a decoded value, at a reader's ask
        final n = _u32(), out = Int32List(n);
        for (var i = 0; i < n; i++) {
          out[i] = data.getInt32(at + i * 4, Endian.little);
        }
        at += n * 4;
        return out;
      case _tagUint8s:
        final n = _u32();
        // alloc: a decoded value, at a reader's ask
        final out = Uint8List.fromList(Uint8List.sublistView(data, at, at + n));
        at += n;
        return out;
      case _tagList:
        // alloc: a decoded value, at a reader's ask
        final n = _u32(), out = List<Object?>.filled(n, null, growable: true);
        for (var i = 0; i < n; i++) {
          out[i] = value();
        }
        return out;
      case _tagMap:
        // alloc: a decoded value, at a reader's ask
        final n = _u32(), out = <Object?, Object?>{};
        for (var i = 0; i < n; i++) {
          final k = value();
          out[k] = value();
        }
        return out;
    }
    throw StateError('A value of the object form has the tag $tag.');
  }
}

/// The encoder of the stores of this isolate.
final _bytesOut = _BytesOut();

extension PropSetBytes on PropSet {
  /// Encodes [v] into the set's bytes and writes their offset and length
  /// into the words at [at].
  void _putBytes(int at, Object? v) {
    final r = _rows, out = _bytesOut..n = 0;
    // The words' place in the set, which a store made again moves.
    final rel = at - _wrd;
    out.value(v);
    final n = out.n;
    if (_bused + n > _bcap) _makeRoom(n, rel);
    if (_gen != r.gen) _sync();
    at = _wrd + rel;
    final from = _byt + _bused;
    r.bytes.setRange(from, from + n, out.buf);
    r.stampBytes(_e, from, from + n);
    r.wordBits[at] = _bused;
    r.wordBits[at + 1] = n;
    // The encoding's number, which a reader's memo tells it by.
    r.wordBits[at + 2] = ++r.encodings;
    r.stampWords(_e, at, at + 3);
    _bused += n;
    _blive += n;
  }

  /// The bytes of the value of the object form in the words at [at] are
  /// replaced or removed.
  void _dropBytes(int at) => _blive -= _rows.wordBits[at + 1];

  /// Makes room for [n] more bytes: the live bytes are compacted into a
  /// range with twice their room, at least [n] more. The value in the words
  /// [writing] after the set's first word is being replaced and stays out.
  // alloc-cold: a set's bytes outgrow their room
  void _makeRoom(int n, int writing) {
    final r = _rows;
    if (_gen != r.gen) _sync();
    var cap = _bcap == 0 ? 256 : _bcap;
    while (cap < (_blive + n) * 2) {
      cap *= 2;
    }
    // alloc: the set's bytes while their range moves
    final old = r.bytes.sublist(_byt, _byt + _bused);
    r.reserveBytes(_e, cap);
    _bcap = cap;
    _sync();
    // The live values go from the range's start, in record order.
    var to = 0;
    final bytes = r.bytes, bits = r.wordBits;
    for (var i = 0; i < _used; i++) {
      if (_valueAt(i) == null) continue;
      if (r.info[_inf + i * _infoWords + 3] != _formObject) continue;
      if (i * _wordsPer == writing) continue;
      final w = _wrd + i * _wordsPer;
      final from = bits[w], len = bits[w + 1];
      bytes.setRange(_byt + to, _byt + to + len, old, from);
      bits[w] = to;
      r.stampWords(_e, w, w + 1);
      to += len;
    }
    r.stampBytes(_e, _byt, _byt + to);
    _bused = _blive = to;
  }

  /// Encodes every own value of the object form, whose words held no bytes
  /// before.
  void _encodeBytes() {
    final r = _rows;
    if (_gen != r.gen) _sync();
    for (var i = 0; i < _used; i++) {
      if (r.info[_inf + i * _infoWords + 3] != _formObject) continue;
      final w = _wrd + i * _wordsPer;
      r.wordBits[w] = 0;
      r.wordBits[w + 1] = 0;
      r.stampWords(_e, w, w + 2);
    }
    for (var i = 0; i < _used; i++) {
      final v = _valueAt(i);
      if (v == null) continue;
      if (_rows.info[_inf + i * _infoWords + 3] != _formObject) continue;
      _putBytes(_wrd + i * _wordsPer, v.value);
    }
  }

  /// Encodes the value of [crc] again after a change in place.
  void _reencode(int crc) {
    final i = _find(crc);
    if (i < 0) return;
    final r = _rows, v = r.values[_rec + i];
    if (v == null || r.info[_inf + i * _infoWords + 3] != _formObject) return;
    final at = _wrd + i * _wordsPer;
    _dropBytes(at);
    _putBytes(at, v.value);
  }
}
