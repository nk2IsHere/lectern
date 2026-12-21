// The property sets as entities of the property store's own ECS store.
part of 'property_store.dart';

/// The kinds of a record in the info's third word.
const _kindLive = 1, _kindRemoved = 2;

/// A record's info has four words, the type id, the version, the kind and
/// the value's form.
const _infoWords = 4;

/// A key's slot in a set's index.
@pragma('vm:prefer-inline')
int _keyHash(int crc) => (crc ^ (crc >>> 29) ^ (crc >>> 47)) & 0x3fffffff;

/// The rows of a [PropertyStore]'s sets. A set gets an entity when it is
/// made, with its flags, write target and versions ([PropsTable]), its
/// parents ([PropParentsTable]) and the answers of its parents for keys
/// that it lacks ([PropFoundTable]). At its first key it gets its records
/// in insertion order ([PropRecordsTable]) and an open-addressing index
/// over them ([PropIndexTable]). A record's words hold its value unless the
/// value has the object form. The values are also a Dart table beside the
/// records, which the sim's readers read. The value of a set's record i is
/// [values] at the set's first record plus i, and the value of its answer i
/// is [found] at its first answer plus i. A set reads the pools in place at
/// the offsets that it keeps of its ranges. A full pool or capacity grows
/// the store in place and moves [gen]. [growAhead] grows the value tables.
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

  /// The sizes of the first store, which a scene of many sets doubles. The
  /// small pools of the parents and the answers take the room of an episode
  /// of S2 from the start.
  int _capacity = 1024;
  final _pools = <String, int>{
    'PropRecords.crc': 8192,
    'PropRecords.info': 8192,
    'PropRecords.words': 8192,
    'PropIndex.entries': 16384,
    'PropParents.ids': 1 << 17,
    'PropFound.crc': 1 << 17,
    'PropFound.owner': 1 << 17,
    'PropFound.hash': 1 << 18,
  };

  /// The address space that the store reserves, room for S2's largest
  /// store several times over. The store grows in place within it and
  /// takes memory only for the records in use.
  static const _room = (
    capacity: 1 << 20,
    pools: {
      'PropRecords.crc': 1 << 23,
      'PropRecords.info': 1 << 23,
      'PropRecords.words': 1 << 23,
      'PropIndex.entries': 1 << 24,
      'PropParents.ids': 1 << 22,
      'PropFound.crc': 1 << 22,
      'PropFound.owner': 1 << 22,
      'PropFound.hash': 1 << 23,
    },
  );

  /// Moves when the store is made again.
  int gen = 0;

  /// The bound slot's crcs with one int64 a record, its infos with four
  /// words a record, its value words with four a record and its index
  /// entries. The words are read as int64 bits or as doubles by the form.
  /// The store is not published, so a write of the words in place needs no
  /// page stamp.
  Int64List crc = Int64List(0);
  Uint32List info = Uint32List(0);
  Int64List wordBits = Int64List(0);
  Float64List wordFloats = Float64List(0);
  Int32List index = Int32List(0);

  /// The bound slot's parent entities, the found answers' crcs with one
  /// int64 an answer, their owners and their index slots.
  Int32List parentIds = Int32List(0);
  Int64List foundCrc = Int64List(0);
  Int32List foundOwner = Int32List(0);
  Int32List foundSlots = Int32List(0);

  /// The value of each record of the crc pool, by its position.
  List<PropValue?> values = const [];

  /// The value of each found answer, by its position.
  List<PropValue?> found = const [];

  /// The index of a set without records, which has one empty slot.
  int empty = 0;

  /// The type names by id. Id 0 is none. A container type's values keep
  /// the object form. The game changes them in place.
  final types = <String>[''];
  final _typeIds = <String, int>{};
  final containers = <bool>[false];

  /// The Strings of the records' words by id, with the records that hold
  /// each. An id that no record holds is free for the next new String.
  final strings = <String?>[];
  final _stringIds = <String, int>{};
  Int32List _stringRefs = Int32List(64);
  final _freeStrings = <int>[];

  /// The ids that took a new String since the last delta, in a tracked
  /// store.
  List<int>? newStrings;

  /// The stores made so far.
  int stores = 0;

  // alloc-cold: a store and its tables
  void _make() {
    _w = FrameWriter.create(
      propsSchema,
      capacity: _capacity,
      pools: _pools,
      slots: 1,
      room: _room,
    );
    _t = PropsTables(_w);
    _memory.writer = _w;
    stores++;
    // No reader on another isolate reads the store yet. It stays in its
    // first frame and is not published.
    _w.begin(1);
    values = List<PropValue?>.filled(_pools['PropRecords.crc']!, null);
    found = List<PropValue?>.filled(_pools['PropFound.crc']!, null);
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
    final w = wordFloats = _t.propRecords.wordsData;
    wordBits = w.buffer.asInt64List(w.offsetInBytes, w.length);
    index = _t.propIndex.entriesData;
    parentIds = _t.propParents.idsData;
    final f = _t.propFound.crcData;
    foundCrc = f.buffer.asInt64List(f.offsetInBytes, f.length >> 1);
    foundOwner = _t.propFound.ownerData;
    foundSlots = _t.propFound.hashData;
  }

  /// [s]'s id, held once more by a record.
  int stringId(String s) {
    final id = _stringIds[s] ?? _newString(s);
    _stringRefs[id]++;
    return id;
  }

  // alloc-cold: a String first held by a record
  int _newString(String s) {
    final int id;
    if (_freeStrings.isNotEmpty) {
      id = _freeStrings.removeLast();
      strings[id] = s;
    } else {
      id = strings.length;
      strings.add(s);
      if (id == _stringRefs.length) {
        _stringRefs = Int32List(id * 2)..setRange(0, id, _stringRefs);
      }
    }
    newStrings?.add(id);
    return _stringIds[s] = id;
  }

  /// Lets go of the Strings that the words at [at] hold by [form].
  void releaseWords(int at, int form) =>
      releaseIds(form, wordBits[at], wordBits[at + 1]);

  /// Lets go of the Strings of a value of [form] whose first two words
  /// were [w0] and [w1].
  void releaseIds(int form, int w0, int w1) {
    final f = form & 0xFF;
    if (f != _formString && f != _formSym && f != _formHandle) return;
    _releaseString(w0);
    if (f != _formString && form & _formNamed != 0) _releaseString(w1);
  }

  void _releaseString(int id) {
    if (--_stringRefs[id] > 0) return;
    _stringIds.remove(strings[id]);
    strings[id] = null;
    _freeStrings.add(id);
  }

  /// [type]'s id.
  @pragma('vm:prefer-inline')
  int typeId(String type) => _typeIds[type] ?? _newType(type);

  // alloc-cold: a type name first written
  int _newType(String type) {
    types.add(type);
    containers.add(PropSet._containerPrefixes.any(type.startsWith));
    return _typeIds[type] = types.length - 1;
  }

  /// A new entity for [set] without parents, answers or records.
  int spawn(PropSet set) {
    if (_w.highWater == _capacity && _w.live == _capacity) _grow();
    final id = _w.spawn();
    _t.props.add(id);
    _t.propParents.add(id);
    _t.propFound.add(id);
    _t.props
      ..setFoundStruct(id, -1)
      ..setDeepClock(id, -1);
    // alloc: once per set
    _gone.attach(set, id);
    return id;
  }

  /// Gives [id] records and an index with room for [cap] records.
  void addRecords(int id, int cap) {
    _t.propRecords.add(id);
    _t.propIndex.add(id);
    reserve(id, cap, 0, cap * 2);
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
      ..resizeWords(id, cap)
      ..resizeCrc(id, used)
      ..resizeInfo(id, used)
      ..resizeWords(id, used);
    x
      ..resizeEntries(id, 0)
      ..resizeEntries(id, slots);
    if (_w.poolTop(0) > values.length) {
      values = _longer(values, _fitting(values.length, _w.poolTop(0)));
    }
  }

  /// Makes the store again when a pool has no room for [id]'s ranges.
  void _fit(int id, int cap, int slots) {
    final fits =
        _w.fitsPool(0, id, cap) &&
        _w.fitsPool(1, id, cap) &&
        _w.fitsPool(2, id, cap) &&
        _w.fitsPool(3, id, slots);
    if (fits) return;
    _grow(records: cap, entries: slots);
  }

  /// Sets [id]'s parents to [n] entities, which the caller writes. The
  /// store is made again when the pool has no room.
  void resizeParents(int id, int n) {
    if (!_w.fitsPool(4, id, n)) _grow(parents: n);
    _t.propParents.resizeIds(id, n);
  }

  /// Gives [id] room for [cap] answers with [used] of them held and [slots]
  /// empty slots. A range that moves keeps its answers.
  void reserveFound(int id, int cap, int used, int slots) {
    final fits =
        _w.fitsPool(5, id, cap) &&
        _w.fitsPool(6, id, cap) &&
        _w.fitsPool(7, id, slots);
    if (!fits) _grow(found: cap, foundSlots: slots);
    _reserveFound(id, cap, used, slots);
  }

  void _reserveFound(int id, int cap, int used, int slots) {
    _t.propFound
      ..resizeCrc(id, cap)
      ..resizeOwner(id, cap)
      ..resizeCrc(id, used)
      ..resizeOwner(id, used)
      ..resizeHash(id, 0)
      ..resizeHash(id, slots);
    if (_w.poolTop(5) > found.length) {
      found = _longer(found, _fitting(found.length, _w.poolTop(5)));
    }
  }

  // alloc-cold: a store or a value table more than half full at a load point
  /// Makes each value table at least twice as long as the range in use of
  /// its pool and grows the store's pools and capacity that are more than
  /// half full, which a load point calls. A table grows in play only when
  /// its records more than double between two load points, the store when
  /// its records or sets grow by half.
  void growAhead() {
    values = _longer(values, _fitting(values.length, 2 * _w.poolTop(0)));
    found = _longer(found, _fitting(found.length, 2 * _w.poolTop(5)));
    _grow(ahead: true);
  }

  /// Writes answer [i] of [id]: [crc] and its [owner].
  void writeFound(int id, int i, int crc, int owner) {
    _t.propFound
      ..setCrc(id, i, 0, crc & 0xFFFFFFFF)
      ..setCrc(id, i, 1, crc >>> 32)
      ..setOwner(id, i, owner);
  }

  /// Sets [id]'s count of answers to [used].
  void resizeFound(int id, int used) {
    _t.propFound
      ..resizeCrc(id, used)
      ..resizeOwner(id, used);
  }

  /// The first answer of [id] in the found crc pool.
  int foundOf(int id) => _t.propFound.crcOffset(id) >> 1;

  /// The first owner of [id]'s answers.
  int ownersOf(int id) => _t.propFound.ownerOffset(id);

  /// The first slot of [id]'s answers' index.
  int foundSlotsOf(int id) => _t.propFound.hashOffset(id);

  /// The first of [id]'s parents.
  int parentsOf(int id) => _t.propParents.idsOffset(id);

  /// [id]'s count of parents.
  int parentCount(int id) => _t.propParents.idsLength(id);

  /// [id]'s count of answers.
  int foundCount(int id) => _t.propFound.crcLength(id);

  /// [id]'s room for answers.
  int foundSlotCount(int id) => _t.propFound.hashLength(id);

  /// Whether [id] has records.
  bool hasRecords(int id) => _t.propRecords.has(id);

  /// The first record of [id] in the crc pool.
  int recordOf(int id) => _t.propRecords.crcOffset(id) >> 1;

  /// The first word of [id]'s records in the info pool.
  int infoOf(int id) => _t.propRecords.infoOffset(id);

  /// The first word of [id]'s records in the words pool. The pools place
  /// their ranges apart.
  int wordsOf(int id) => _t.propRecords.wordsOffset(id);

  /// The first slot of [id]'s index.
  int indexOf(int id) => _t.propIndex.entriesOffset(id);

  /// Writes [crc], the type, the version, the kind and the value's form
  /// into record [i] of [id].
  void write(
    int id,
    int i,
    int crc,
    int type,
    int version,
    int kind,
    int form,
  ) {
    _t.propRecords
      ..setCrc(id, i, 0, crc & 0xFFFFFFFF)
      ..setCrc(id, i, 1, crc >>> 32)
      ..setInfo(id, i, 0, type)
      ..setInfo(id, i, 1, version & 0xFFFFFFFF)
      ..setInfo(id, i, 2, kind)
      ..setInfo(id, i, 3, form);
  }

  /// Marks record [i] of [id] removed at [version]. Its words hold nothing.
  void remove(int id, int i, int version) {
    _t.propRecords
      ..setInfo(id, i, 1, version & 0xFFFFFFFF)
      ..setInfo(id, i, 2, _kindRemoved)
      ..setInfo(id, i, 3, _formObject);
  }

  /// Sets [id]'s length to [used] records.
  void resize(int id, int used) {
    _t.propRecords
      ..resizeCrc(id, used)
      ..resizeInfo(id, used)
      ..resizeWords(id, used);
  }

  /// Puts record [i] into slot [slot] of [id]'s index.
  void place(int id, int slot, int i) =>
      _t.propIndex.setEntries(id, slot, i + 1);

  void _release(int id) {
    if (hasRecords(id)) {
      final at = recordOf(id), n = _t.propRecords.crcLength(id);
      final inf = infoOf(id), wrd = wordsOf(id);
      for (var i = 0; i < n; i++) {
        releaseWords(wrd + i * _wordsPer, info[inf + i * _infoWords + 3]);
      }
      values.fillRange(at, at + n, null);
    }
    final f = foundOf(id);
    found.fillRange(f, f + foundCount(id), null);
    _w.despawn(id);
  }

  // alloc-cold: a store too small
  /// Makes the store again with every pool and the capacity that are more
  /// than three quarters full doubled, counting a new range of [records],
  /// [entries], [parents], [found] and [foundSlots] records of the pools
  /// that a write needs. [ahead] doubles those more than half full and keeps
  /// the store when none is. The entities, their rows, their
  /// ranges and their values keep their places.
  void _grow({
    int records = 0,
    int entries = 0,
    int parents = 0,
    int found = 0,
    int foundSlots = 0,
    bool ahead = false,
  }) {
    final old = _w;
    final was = _capacity + _pools.values.fold(0, (a, b) => a + b);
    for (var p = 0; p < _poolNames.length; p++) {
      final need = switch (p) {
        0 || 1 || 2 => records,
        3 => entries,
        4 => parents,
        5 || 6 => found,
        _ => foundSlots,
      };
      final name = _poolNames[p];
      _pools[name] = _roomFor(_pools[name]!, old.poolTop(p) + need, ahead);
    }
    final capacity = _roomFor(_capacity, old.live + 1, ahead);
    _capacity = ahead && capacity > maxCapacity ? maxCapacity : capacity;
    if (ahead && _capacity + _pools.values.fold(0, (a, b) => a + b) == was) {
      return;
    }
    _w = FrameWriter.grown(old, capacity: _capacity, pools: _pools);
    _t = PropsTables(_w);
    _memory.writer = _w;
    stores++;
    _bind();
    gen++;
    _memory.retire(old);
  }

  /// [size] doubled until it holds [used].
  static int _fitting(int size, int used) {
    var n = size;
    while (n < used) {
      n *= 2;
    }
    return n;
  }

  /// [size] doubled until [used] fills three quarters of it at most, or
  /// half [ahead] of a load point.
  static int _roomFor(int size, int used, bool ahead) {
    var n = size;
    while (ahead ? used * 2 > n : used * 4 > n * 3) {
      n *= 2;
    }
    return n;
  }

  // alloc-cold: a value table that grows by doubling
  /// [list] with room for [n] values, the new ones null.
  static List<PropValue?> _longer(List<PropValue?> list, int n) {
    if (list.length == n) return list;
    return List<PropValue?>.filled(n, null)..setRange(0, list.length, list);
  }

  /// The pool fields of [propsSchema] in their order, as [FrameWriter]'s
  /// pool numbers count them.
  static const _poolNames = [
    'PropRecords.crc',
    'PropRecords.info',
    'PropRecords.words',
    'PropIndex.entries',
    'PropParents.ids',
    'PropFound.crc',
    'PropFound.owner',
    'PropFound.hash',
  ];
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
