// The property sets' own keys as records of the property store's own ECS
// store.
part of 'property_store.dart';

/// The kinds of a record in the info's third word.
const _kindLive = 1, _kindRemoved = 2;

/// A record's info has three words, the type id, the version and the kind.
const _infoWords = 3;

/// A key's slot in a set's index.
@pragma('vm:prefer-inline')
int _keyHash(int crc) => (crc ^ (crc >>> 29) ^ (crc >>> 47)) & 0x3fffffff;

/// The records of a [PropertyStore]'s sets. A set gets an entity at its
/// first key, with its records in insertion order ([PropRecordsTable]) and
/// an open-addressing index over them ([PropIndexTable]). The values are a
/// Dart table beside the records. The value of a set's record i is
/// [values] at the set's first record plus i. A set reads [crc], [index]
/// and [values] in place at the offsets that it keeps of its ranges. The
/// offsets change when the store is made again, which moves [gen].
final class _PropRows {
  // alloc-cold: once per property store
  _PropRows() {
    _make();
    _finalizer.attach(this, _memory, detach: this);
  }

  final _memory = _RowsMemory();
  static final _finalizer = Finalizer<_RowsMemory>((m) => m.free());

  /// Lets the entity of a set that is gone go, with its values.
  // alloc-cold: once per property store
  late final _gone = Finalizer<int>(_release);

  late FrameWriter _w;
  late PropsTables _t;

  /// The sizes of the first store, which a scene of many sets doubles.
  int _capacity = 1024;
  final _pools = <String, int>{
    'PropRecords.crc': 8192,
    'PropRecords.info': 8192,
    'PropIndex.entries': 16384,
  };

  /// Moves when the store is made again.
  int gen = 0;

  /// The bound slot's crcs with one int64 a record, its infos with three
  /// words a record and its index entries.
  Int64List crc = Int64List(0);
  Uint32List info = Uint32List(0);
  Int32List index = Int32List(0);

  /// The value of each record of the crc pool, by its position.
  List<PropValue?> values = const [];

  /// The index of a set without records, which has one empty slot.
  int empty = 0;

  /// The type names by id. Id 0 is none.
  final _types = <String>[''];
  final _typeIds = <String, int>{};

  /// The stores made so far.
  int stores = 0;

  // alloc-cold: a store and its tables
  void _make() {
    _w = FrameWriter.create(
      propsSchema,
      capacity: _capacity,
      pools: _pools,
      slots: 2,
    );
    _t = PropsTables(_w);
    _memory.writer = _w;
    stores++;
    // No reader on another isolate reads the store yet. It stays in its
    // first frame and is not published.
    _w.begin(1);
    values = List<PropValue?>.filled(_pools['PropRecords.crc']!, null);
    final e = _w.spawn();
    _t.propIndex
      ..add(e)
      ..resizeEntries(e, 1);
    empty = _t.propIndex.entriesOffset(e);
    _bind();
  }

  void _bind() {
    final c = _t.propRecords.crcData;
    crc = c.buffer.asInt64List(c.offsetInBytes, c.length >> 1);
    info = _t.propRecords.infoData;
    index = _t.propIndex.entriesData;
  }

  /// [type]'s id.
  @pragma('vm:prefer-inline')
  int typeId(String type) => _typeIds[type] ?? _newType(type);

  // alloc-cold: a type name first written
  int _newType(String type) {
    _types.add(type);
    return _typeIds[type] = _types.length - 1;
  }

  /// A new entity for [set] with room for [cap] records.
  int spawn(PropSet set, int cap) {
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(capacity: _capacity * 2);
    }
    final id = _w.spawn();
    _t.propRecords.add(id);
    _t.propIndex.add(id);
    reserve(id, cap, 0, cap * 2);
    // alloc: a set's first key, once per set
    _gone.attach(set, id, detach: set);
    return id;
  }

  /// Gives [id] room for [cap] records with [used] of them held. Its index
  /// gets [slots] empty slots. The store is made again when it has no room.
  /// A range that moves keeps its records.
  void reserve(int id, int cap, int used, int slots) {
    _fit(id, cap, slots);
    _reserve(id, cap, used, slots);
  }

  /// [reserve] in this store, which has the room.
  void _reserve(int id, int cap, int used, int slots) {
    final r = _t.propRecords, x = _t.propIndex;
    r
      ..resizeCrc(id, cap)
      ..resizeInfo(id, cap)
      ..resizeCrc(id, used)
      ..resizeInfo(id, used);
    x
      ..resizeEntries(id, 0)
      ..resizeEntries(id, slots);
  }

  /// Makes the store again when a pool has no room for [id]'s ranges.
  void _fit(int id, int cap, int slots) {
    final fits =
        _w.fitsPool(0, id, cap) &&
        _w.fitsPool(1, id, cap) &&
        _w.fitsPool(2, id, slots);
    if (fits) return;
    var records = _pools['PropRecords.crc']!;
    while (records < cap * 4) {
      records *= 2;
    }
    var entries = _pools['PropIndex.entries']!;
    while (entries < slots * 4) {
      entries *= 2;
    }
    _remake(records: records * 2, entries: entries * 2);
  }

  /// The first record of [id] in the crc pool.
  int recordOf(int id) => _t.propRecords.crcOffset(id) >> 1;

  /// The first word of [id]'s records in the info pool.
  int infoOf(int id) => _t.propRecords.infoOffset(id);

  /// The first slot of [id]'s index.
  int indexOf(int id) => _t.propIndex.entriesOffset(id);

  /// Writes [crc], the type, the version and the kind into record [i] of
  /// [id].
  void write(int id, int i, int crc, int type, int version, int kind) {
    _t.propRecords
      ..setCrc(id, i, 0, crc & 0xFFFFFFFF)
      ..setCrc(id, i, 1, crc >>> 32)
      ..setInfo(id, i, 0, type)
      ..setInfo(id, i, 1, version & 0xFFFFFFFF)
      ..setInfo(id, i, 2, kind);
  }

  /// Marks record [i] of [id] removed at [version].
  void remove(int id, int i, int version) {
    _t.propRecords
      ..setInfo(id, i, 1, version & 0xFFFFFFFF)
      ..setInfo(id, i, 2, _kindRemoved);
  }

  /// Sets [id]'s length to [used] records.
  void resize(int id, int used) {
    _t.propRecords
      ..resizeCrc(id, used)
      ..resizeInfo(id, used);
  }

  /// Puts record [i] into slot [slot] of [id]'s index.
  void place(int id, int slot, int i) =>
      _t.propIndex.setEntries(id, slot, i + 1);

  void _release(int id) {
    final at = recordOf(id), n = _t.propRecords.crcLength(id);
    values.fillRange(at, at + n, null);
    _w.despawn(id);
  }

  // alloc-cold: a store too small
  void _remake({int? capacity, int? records, int? entries}) {
    final old = _w, oldT = _t, oldValues = values;
    if (capacity != null) _capacity = capacity;
    if (records != null) {
      _pools['PropRecords.crc'] = records;
      _pools['PropRecords.info'] = records;
    }
    if (entries != null) _pools['PropIndex.entries'] = entries;
    final hw = old.highWater;
    final oldRecords = oldT.propRecords, oldIndex = oldT.propIndex;
    _make();
    final r = _t.propRecords, x = _t.propIndex;
    // The empty index takes entity 0 again. The other entities keep their
    // ids.
    final dead = <int>[];
    for (var id = 1; id < hw; id++) {
      final got = _w.spawn();
      assert(got == id);
      if (!old.isAlive(id)) {
        dead.add(id);
        continue;
      }
      r.add(id);
      x.add(id);
      final used = oldRecords.crcLength(id);
      final slots = oldIndex.entriesLength(id);
      // The new store has at least the old one's room and takes the ranges
      // without gaps. Each one fits.
      _reserve(id, slots >> 1, used, slots);
      final c0 = oldRecords.crcOffset(id), i0 = oldRecords.infoOffset(id);
      final oc = oldRecords.crcData, oi = oldRecords.infoData;
      for (var i = 0; i < used; i++) {
        r
          ..setCrc(id, i, 0, oc[c0 + 2 * i])
          ..setCrc(id, i, 1, oc[c0 + 2 * i + 1]);
        for (var k = 0; k < _infoWords; k++) {
          r.setInfo(id, i, k, oi[i0 + _infoWords * i + k]);
        }
      }
      final x0 = oldIndex.entriesOffset(id), ox = oldIndex.entriesData;
      for (var s = 0; s < slots; s++) {
        final v = ox[x0 + s];
        if (v != 0) x.setEntries(id, s, v);
      }
      final from = c0 >> 1, to = recordOf(id);
      values.setRange(to, to + used, oldValues, from);
    }
    for (final id in dead) {
      _w.despawn(id);
    }
    gen++;
    _memory.retire(old);
  }
}

/// The native memory of a store of rows, which the finalizer frees when
/// the store is let go.
final class _RowsMemory {
  FrameWriter? writer;

  // alloc-cold: a store too small
  void retire(FrameWriter w) => unawaited(w.close());

  void free() {
    final w = writer;
    if (w != null) unawaited(w.close());
  }
}
