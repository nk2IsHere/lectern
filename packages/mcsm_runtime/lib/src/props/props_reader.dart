// A reader of the sim's property store on another isolate, which reads the
// published sets in place.
part of 'property_store.dart';

/// Reads the sets of a published property store in the slot of one frame
/// ([bind]). It attaches to each store that a frame's tables start
/// ([apply]) and keeps the slots that arrive until a frame binds one. A
/// record is its set's entity << 32 | its index among the set's records.
final class PropsReader {
  /// A reader that keeps at most [keepMost] slots unbound. A store's
  /// readers keep fewer slots together than the store has less one, which
  /// the writer takes for its next frame.
  PropsReader({this.keepMost = 2});

  /// The slots kept unbound at most. One more binds the newest of them,
  /// which lets the older ones go.
  final int keepMost;

  FrameReader? _reader;
  PropsTables? _t;

  /// The store attached, as the count of stores made, 0 before the first.
  int store = 0;

  /// The Strings by id, the type names by id and each set's store key and
  /// name by entity.
  final strings = <String?>[];
  final types = <String>[];
  final keyOf = <String?>[];
  final nameOf = <String?>[];
  final _entityOf = <String, int>{};
  final _entityOfId = <int, int>{};
  final _idOf = <int>[];

  /// The views of each slot's crcs and value words, made at an attach.
  /// Each slot's value words as two 32-bit words each, which compare
  /// without an int64 element read.
  List<Uint32List> _halves = const [];
  List<Int64List> _bits = const [];
  List<Float64List> _floats = const [];
  List<ByteData> _bytes = const [];

  /// The walk that last visited each entity.
  var _visit = Int32List(0);
  int _epoch = 0;

  /// Each entity's deep version and the bind it was found at.
  var _deep = Float64List(0);
  var _deepAt = Int32List(0);
  int _binds = 1;

  PropTables? _applied;

  /// Reads that a backed replica answered from the bound frame
  /// ([PropertyStore.backing]).
  int inPlace = 0;

  /// Frames bound, and frames without a slot to bind.
  int bound = 0, missed = 0;

  /// The reader of the store, null before the first.
  FrameReader? get reader => _reader;

  /// Moves when a store is attached and when sets are made or let go. A
  /// set found by its store key holds while it is the same.
  int serial = 0;

  /// Applies a frame's table changes once, in frame order.
  void apply(PropTables? t) {
    if (t == null || identical(t, _applied)) return;
    _applied = t;
    if (t.descriptor case final d?) _attach(d, t.store);
    if (t.sets.isNotEmpty || t.gone.isNotEmpty) serial++;
    for (final id in t.gone) {
      if (id >= keyOf.length) continue;
      if (keyOf[id] case final k?) _entityOf.remove(k);
      _entityOfId.remove(_idOf[id]);
      _idOf[id] = 0;
      keyOf[id] = null;
      nameOf[id] = null;
    }
    for (var i = 0; i < t.sets.length; i++) {
      final id = t.sets[i], key = t.keys[i];
      while (keyOf.length <= id) {
        keyOf.add(null);
        nameOf.add(null);
        _idOf.add(0);
      }
      keyOf[id] = key;
      nameOf[id] = t.names[i];
      if (key != null) _entityOf[key] = id;
      if (i < t.ids.length) {
        _idOf[id] = t.ids[i];
        _entityOfId[t.ids[i]] = id;
      }
    }
    if (t.types.isNotEmpty) {
      types
        ..length = t.firstType
        ..addAll(t.types);
    }
    for (var i = 0; i < t.stringIds.length; i++) {
      final id = t.stringIds[i];
      while (strings.length <= id) {
        strings.add(null);
      }
      strings[id] = t.strings[i];
    }
  }

  // alloc-cold: a store attached at its start
  void _attach(StoreDescriptor d, int store) {
    close();
    final r = _reader = FrameReader.attach(propsSchema, d);
    _t = PropsTables(r);
    _halves = [
      for (final v in r.poolViews(2).f64())
        v.buffer.asUint32List(v.offsetInBytes, v.length * 2),
    ];
    _bits = r.poolViews(2).i64();
    _floats = r.poolViews(2).f64();
    _bytes = [for (final v in r.poolViews(8).u8()) ByteData.sublistView(v)];
    this.store = store;
    _binds++;
    serial++;
    _memo.clear();
    strings.clear();
    types.clear();
    keyOf.clear();
    nameOf.clear();
    _entityOf.clear();
    _entityOfId.clear();
    _idOf.clear();
    r.listen(_onKept, keep: true);
  }

  void _onKept(int frame) {
    final r = _reader!;
    if (r.kept > keepMost) r.bindFrame(frame);
  }

  /// Returns true when the slot of [frame] of the [store]th store is bound
  /// or kept.
  bool has(int store, int frame) {
    final r = _reader;
    if (r == null || store != this.store || frame == 0) return false;
    return r.slot >= 0 && r.frame == frame || r.keeps(frame);
  }

  // alloc-cold: a wait after a store's attach
  /// Waits until the slot of [frame] of the [store]th store has arrived, at
  /// most [timeout]. Returns false at the timeout.
  Future<bool> arrival(int store, int frame, Duration timeout) async {
    final sw = Stopwatch()..start();
    while (!has(store, frame)) {
      if (sw.elapsed > timeout) return false;
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return true;
  }

  /// Binds the slot of [frame] of the [store]th store. Returns false when
  /// it has not arrived or was let go. The slot bound before then stays.
  bool bind(int store, int frame) {
    final r = _reader;
    if (r == null || store != this.store || frame == 0) {
      missed++;
      return false;
    }
    if (r.slot >= 0 && r.frame == frame) return true;
    if (!r.bindFrame(frame)) {
      missed++;
      return false;
    }
    bound++;
    _binds++;
    return true;
  }

  /// Whether [set] is a live entity of the bound slot.
  bool live(int set) {
    final r = _reader;
    return set > 0 && r != null && r.slot >= 0 && r.isAlive(set);
  }

  /// The value of [crc] in [set] or its parents, as [valueAt] gives it,
  /// or null when none has it.
  Object? value(int set, int crc) {
    final rec = get(set, crc);
    return rec < 0 ? null : valueAt(rec);
  }

  /// The value of [crc] in [set] or its parents as a [PropValue], the same
  /// object while its record holds the same value.
  PropValue? propValue(int set, int crc) {
    final rec = get(set, crc);
    return rec < 0 ? null : _memo.of(this, rec, crc);
  }

  /// The value of [crc] among the own keys of [set] as a [PropValue].
  PropValue? ownPropValue(int set, int crc) {
    final rec = own(set, crc);
    return rec < 0 ? null : _memo.of(this, rec, crc);
  }

  /// [rec]'s value of [crc] as a [PropValue] ([propValue]).
  PropValue recordValue(int rec, int crc) => _memo.of(this, rec, crc);

  final _memo = _ReadMemo();

  /// Whether [rec] holds [crc] with the type, form and words at [at] of
  /// [keys]. The words go as 32-bit halves.
  bool _sameRecord(int rec, int crc, Int64List keys, int at) {
    final set = rec >>> 32, i = rec & 0xFFFFFFFF;
    _place(set);
    final info = _t!.propRecords.infoData, inf = _pInf[set] + i * _infoWords;
    final h = _halves[_reader!.slot], w = (_pWrd[set] + i * _wordsPer) * 2;
    if (keys[at] != crc ||
        keys[at + 1] != (info[inf] << 32 | info[inf + 3]) ||
        keys[at + 2] != info[inf + 1]) {
      return false;
    }
    for (var k = 0; k < 8; k += 2) {
      if (keys[at + 3 + (k >> 1)] != (h[w + k + 1] << 32 | h[w + k])) {
        return false;
      }
    }
    return true;
  }

  /// Writes [rec]'s key, type, form and words at [at] of [keys].
  void _noteRecord(int rec, int crc, Int64List keys, int at) {
    final set = rec >>> 32, i = rec & 0xFFFFFFFF;
    _place(set);
    final info = _t!.propRecords.infoData, inf = _pInf[set] + i * _infoWords;
    final h = _halves[_reader!.slot], w = (_pWrd[set] + i * _wordsPer) * 2;
    keys[at] = crc;
    keys[at + 1] = info[inf] << 32 | info[inf + 3];
    keys[at + 2] = info[inf + 1];
    for (var k = 0; k < 8; k += 2) {
      keys[at + 3 + (k >> 1)] = h[w + k + 1] << 32 | h[w + k];
    }
  }

  /// The own keys of [set] in the bound slot, in their order.
  // alloc-cold: a check's list
  List<int> ownKeysOf(int set) {
    if (!live(set)) return const [];
    _place(set);
    if (_pMask[set] < 0) return const [];
    final recs = _t!.propRecords, n = recs.crcLength(set);
    final words = recs.crcData, info = recs.infoData;
    return [
      for (var i = 0; i < n; i++)
        if (info[_pInf[set] + i * _infoWords + 2] == _kindLive)
          words[(_pRec[set] + i) * 2 + 1] << 32 | words[(_pRec[set] + i) * 2],
    ];
  }

  /// The parents of [set] in the bound slot, as entities in order.
  // alloc-cold: a check's list
  List<int> parentsOf(int set) {
    if (!live(set)) return const [];
    _place(set);
    final ids = _t!.propParents.idsData;
    return [for (var i = 0; i < _pParN[set]; i++) ids[_pPar[set] + i]];
  }

  /// Whether [set] is [target] or inherits from it in the bound slot.
  bool inherits(int set, int target) {
    if (!live(set)) return false;
    _epoch++;
    return _inherits(set, target);
  }

  bool _inherits(int set, int target) {
    if (set == target) return true;
    final r = _reader!;
    if (!r.isAlive(set)) return false;
    _place(set);
    if (set >= _visit.length) _growVisits(set);
    if (_visit[set] == _epoch) return false;
    _visit[set] = _epoch;
    final ids = _t!.propParents.idsData;
    final at = _pPar[set], n = _pParN[set];
    for (var i = 0; i < n; i++) {
      if (_inherits(ids[at + i], target)) return true;
    }
    return false;
  }

  /// The latest version of [set] and of its ancestors in the bound slot:
  /// the set's version, which moves at each change of its keys or parents,
  /// or a higher one of an ancestor's. A cycle counts each set once.
  int deepVersion(int set) {
    if (!live(set)) return 0;
    _epoch++;
    return _deepOf(set);
  }

  int _deepOf(int set) {
    if (!_reader!.isAlive(set)) return 0;
    if (set >= _visit.length) _growVisits(set);
    if (set < _deepAt.length && _deepAt[set] == _binds)
      return _deep[set].toInt();
    if (_visit[set] == _epoch) return 0;
    _visit[set] = _epoch;
    final t = _t!;
    var v = t.props.stamp(set).toInt();
    final p = t.propParents, ids = p.idsData;
    final at = p.idsOffset(set), n = p.idsLength(set);
    for (var i = 0; i < n; i++) {
      final d = _deepOf(ids[at + i]);
      if (d > v) v = d;
    }
    if (set >= _deepAt.length) _growDeep(set);
    _deep[set] = v.toDouble();
    _deepAt[set] = _binds;
    return v;
  }

  // alloc-cold: an entity above every one before
  void _growDeep(int set) {
    final n = set + 1 > _deepAt.length * 2 ? set + 1 : _deepAt.length * 2;
    _deep = Float64List(n)..setRange(0, _deep.length, _deep);
    _deepAt = Int32List(n)..setRange(0, _deepAt.length, _deepAt);
  }

  /// The entity of the set of store key [key], or -1.
  int setOf(String key) => _entityOf[key] ?? -1;

  /// The entity of the set whose id in the published store is [id], or -1.
  int setOfId(int id) => _entityOfId[id] ?? -1;

  /// The record of [crc] among the own keys of [set] in the bound slot, or
  /// -1 when the set lacks it.
  int own(int set, int crc) {
    final t = _t, r = _reader;
    if (t == null || r == null || r.slot < 0 || !r.isAlive(set)) return -1;
    _place(set);
    return _ownPlaced(set, crc, r.slot);
  }

  /// [own] of a live [set] whose places are found, in the bound slot [s].
  /// The crc64 is compared as its two 32-bit words: an int64 element read
  /// of a view gives a value above 2^62 boxed.
  int _ownPlaced(int set, int crc, int s) {
    final mask = _pMask[set];
    if (mask < 0) return -1;
    final t = _t!, index = t.propIndex.entriesData, base = _pIdx[set];
    final words = t.propRecords.crcData, first = _pRec[set] << 1;
    final lo = crc & 0xFFFFFFFF, hi = (crc >>> 32) & 0xFFFFFFFF;
    var slot = _keyHash(crc) & mask;
    while (true) {
      final e = index[base + slot];
      if (e == 0) return -1;
      final at = first + (e - 1) * 2;
      if (words[at] == lo && words[at + 1] == hi) {
        final i = e - 1;
        final kind = t.propRecords.infoData[_pInf[set] + i * _infoWords + 2];
        return kind == _kindLive ? set << 32 | i : -1;
      }
      slot = (slot + 1) & mask;
    }
  }

  /// The places of each entity's ranges in the bound slot, found once a
  /// bind ([_placedAt]): its first record, info word and value word, its
  /// index and its mask (−1 without records) and its parents.
  var _placedAt = Int32List(0);
  var _pRec = Int32List(0), _pInf = Int32List(0), _pWrd = Int32List(0);
  var _pIdx = Int32List(0), _pMask = Int32List(0);
  var _pPar = Int32List(0), _pParN = Int32List(0);

  /// Finds the places of [set]'s ranges in the bound slot, a live entity.
  @pragma('vm:prefer-inline')
  void _place(int set) {
    if (set < _placedAt.length && _placedAt[set] == _binds) return;
    _placeNow(set);
  }

  void _placeNow(int set) {
    if (set >= _placedAt.length) _growPlaces(set);
    final t = _t!, recs = t.propRecords;
    if (recs.has(set)) {
      final x = t.propIndex;
      _pRec[set] = recs.crcOffset(set) >> 1;
      _pInf[set] = recs.infoOffset(set);
      _pWrd[set] = recs.wordsOffset(set);
      _pIdx[set] = x.entriesOffset(set);
      _pMask[set] = x.entriesLength(set) - 1;
    } else {
      _pMask[set] = -1;
    }
    final p = t.propParents;
    _pPar[set] = p.idsOffset(set);
    _pParN[set] = p.idsLength(set);
    _placedAt[set] = _binds;
  }

  // alloc-cold: an entity above every one placed before
  void _growPlaces(int set) {
    final had = _placedAt.length, n = set + 1 > had * 2 ? set + 1 : had * 2;
    Int32List grown(Int32List a) => Int32List(n)..setRange(0, had, a);
    _placedAt = grown(_placedAt);
    _pRec = grown(_pRec);
    _pInf = grown(_pInf);
    _pWrd = grown(_pWrd);
    _pIdx = grown(_pIdx);
    _pMask = grown(_pMask);
    _pPar = grown(_pPar);
    _pParN = grown(_pParN);
  }

  /// The record of [crc] in [set], else in its parents depth first in
  /// order, or -1.
  int get(int set, int crc) {
    if (_t == null) return -1;
    _epoch++;
    return _get(set, crc);
  }

  int _get(int set, int crc) {
    final r = _reader!;
    if (r.slot < 0 || !r.isAlive(set)) return -1;
    _place(set);
    if (set >= _visit.length) _growVisits(set);
    if (_visit[set] == _epoch) return -1;
    _visit[set] = _epoch;
    final own = _ownPlaced(set, crc, r.slot);
    if (own >= 0) return own;
    final ids = _t!.propParents.idsData;
    final at = _pPar[set], n = _pParN[set];
    for (var i = 0; i < n; i++) {
      final found = _get(ids[at + i], crc);
      if (found >= 0) return found;
    }
    return -1;
  }

  // alloc-cold: an entity above every one visited before
  void _growVisits(int set) {
    final n = set + 1 > _visit.length * 2 ? set + 1 : _visit.length * 2;
    _visit = Int32List(n)..setRange(0, _visit.length, _visit);
  }

  /// [rec]'s info word [k]: 0 the type id, 1 the version, 2 the kind and 3
  /// the form.
  int _info(int rec, int k) {
    final set = rec >>> 32;
    _place(set);
    return _t!.propRecords.infoData[_pInf[set] +
        (rec & 0xFFFFFFFF) * _infoWords +
        k];
  }

  /// [rec]'s form, its type name and the version of its last write.
  int formAt(int rec) => _info(rec, 3);
  String typeAt(int rec) => types[_info(rec, 0)];
  int versionAt(int rec) => _info(rec, 1);

  /// The first value word of [rec].
  int _word(int rec) {
    final set = rec >>> 32;
    _place(set);
    return _pWrd[set] + (rec & 0xFFFFFFFF) * _wordsPer;
  }

  /// [rec]'s value word [k] as a double and as its int64 bits.
  double f64At(int rec, int k) => _floats[_reader!.slot][_word(rec) + k];
  int bitsAt(int rec, int k) => _bits[_reader!.slot][_word(rec) + k];

  /// A hash of the bytes of [rec], a value of the object form, which tells
  /// whether a value written again is the same.
  int bytesHash(int rec) {
    final s = _reader!.slot, at = _word(rec);
    final data = _bytes[s], bits = _bits[s];
    final from = _t!.propBytes.dataOffset(rec >>> 32) + bits[at];
    final n = bits[at + 1];
    var h = 0xcbf29ce484222325 ^ n;
    for (var i = 0; i < n; i++) {
      h = (h ^ data.getUint8(from + i)) * 0x100000001b3;
    }
    return h;
  }

  /// [rec]'s value, from its words or for the object form from its bytes.
  /// A list or a map of the object form comes back with `Object?` elements.
  // alloc: a value given back from its words or bytes, at a reader's ask
  Object? valueAt(int rec) {
    final form = formAt(rec), s = _reader!.slot, at = _word(rec);
    if (form != _formObject) {
      return _decodeWords(form, _bits[s], _floats[s], at, strings);
    }
    final from = _t!.propBytes.dataOffset(rec >>> 32) + _bits[s][at];
    // alloc: a decoded value, at a reader's ask
    return _BytesIn(_bytes[s], from).value();
  }

  /// Detaches from the store.
  void close() {
    _reader?.close();
    _reader = null;
    _t = null;
  }
}

/// The values that a reader gave as [PropValue]s by their records, each
/// with the record's key, its type and form, its version and its value's
/// four words. A value is the same object while its record holds them. A
/// String's id can be given again to another String, and a value of the
/// object form can be encoded again at the same place, which the version
/// and the encoding's number in the words tell apart.
final class _ReadMemo {
  static const _stride = 7;
  var _recs = Int64List(1024);
  var _keys = Int64List(1024 * _stride);
  var _vals = List<PropValue?>.filled(1024, null);
  int _used = 0;

  void clear() {
    _recs.fillRange(0, _recs.length, 0);
    _vals.fillRange(0, _vals.length, null);
    _used = 0;
  }

  PropValue of(PropsReader r, int rec, int crc) {
    final mask = _recs.length - 1;
    var slot = _keyHash(rec ^ crc) & mask;
    while (true) {
      final k = _recs[slot];
      if (k == 0) break;
      if (k == rec + 1) {
        if (r._sameRecord(rec, crc, _keys, slot * _stride)) return _vals[slot]!;
        r._noteRecord(rec, crc, _keys, slot * _stride);
        // alloc: a value that its record changed
        return _vals[slot] = PropValue(r.typeAt(rec), r.valueAt(rec));
      }
      slot = (slot + 1) & mask;
    }
    if (_used * 2 >= _recs.length) {
      _grow();
      return of(r, rec, crc);
    }
    r._noteRecord(rec, crc, _keys, slot * _stride);
    // alloc: a record's first value
    final made = PropValue(r.typeAt(rec), r.valueAt(rec));
    _recs[slot] = rec + 1;
    _vals[slot] = made;
    _used++;
    return made;
  }

  // alloc-cold: more records read than before
  void _grow() {
    final recs = _recs, keys = _keys, vals = _vals;
    final n = recs.length * 2;
    _recs = Int64List(n);
    _keys = Int64List(n * _stride);
    _vals = List<PropValue?>.filled(n, null);
    _used = 0;
    final mask = n - 1;
    for (var i = 0; i < recs.length; i++) {
      if (recs[i] == 0) continue;
      var slot = _keyHash((recs[i] - 1) ^ keys[i * _stride]) & mask;
      while (_recs[slot] != 0) {
        slot = (slot + 1) & mask;
      }
      _recs[slot] = recs[i];
      _keys.setRange(
        slot * _stride,
        slot * _stride + _stride,
        keys,
        i * _stride,
      );
      _vals[slot] = vals[i];
      _used++;
    }
  }
}
