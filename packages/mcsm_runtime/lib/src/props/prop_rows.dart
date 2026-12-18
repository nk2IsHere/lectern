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
/// the offsets that it keeps of its ranges. The offsets change when the
/// store is made again, which moves [gen].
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
    'PropRecords.words': 8192,
    'PropIndex.entries': 16384,
    'PropParents.ids': 4096,
    'PropFound.crc': 16384,
    'PropFound.owner': 16384,
    'PropFound.hash': 32768,
    'PropBytes.data': 1 << 18,
  };

  /// Moves when the store is made again.
  int gen = 0;

  /// The open frame of the store, the frames published so far, the
  /// publishes that found every slot held and the bytes that the begins
  /// copied forward.
  int frame = 0, published = 0, slotWaits = 0;

  /// The bytes that the begins copied forward, and their count, without the
  /// whole copies of a store's first frames.
  int copiedTotal = 0, copiedFrames = 0;

  /// Whether the store has a frame open for writes.
  bool open = false;

  /// The bytes that the last begin copied into its slot.
  int get copiedBytes => _w.copiedBytes;

  /// The archetype entry's words and the first byte of each pool, which
  /// [stamped] finds a page by.
  int _entryWords = 0;
  List<int> _poolData = const [];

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

  /// The bound slot's encoded values of the object form, and the
  /// encodings so far.
  Uint8List bytes = Uint8List(0);
  int encodings = 0;

  /// The sets and keys whose values of the object form changed in place
  /// since the last publish, which encodes them again once each.
  final _mutatedSets = <PropSet>[];
  var _mutatedKeys = Int64List(16);

  /// Whether the store encodes its values of the object form as bytes,
  /// which only its readers read: once it may publish to them
  /// ([_PropRowsTables.takeTables]).
  bool get encodesBytes => slots > 2;

  /// Each entity's set, which a store that starts to publish encodes the
  /// values of.
  final _setRefs = <WeakReference<PropSet>?>[];

  /// The noted pairs' hash: each slot the note's index + 1, 0 for empty.
  var _mutatedHash = Int32List(64);

  /// Notes that [crc]'s value in [s] goes into the bytes at the next
  /// publish, once.
  void noteMutated(PropSet s, int crc) {
    if (!encodesBytes) return;
    final n = _mutatedSets.length;
    if (n * 2 >= _mutatedHash.length) _growMutated();
    final hash = _mutatedHash, mask = hash.length - 1;
    var slot = _keyHash(crc ^ s._e) & mask;
    while (true) {
      final i = hash[slot];
      if (i == 0) break;
      if (_mutatedKeys[i - 1] == crc && identical(_mutatedSets[i - 1], s)) {
        return;
      }
      slot = (slot + 1) & mask;
    }
    if (n == _mutatedKeys.length) {
      // alloc: more values changed in a frame than before
      _mutatedKeys = Int64List(n * 2)..setRange(0, n, _mutatedKeys);
    }
    _mutatedKeys[n] = crc;
    _mutatedSets.add(s);
    hash[slot] = n + 1;
  }

  // alloc-cold: more values changed in a frame than before
  void _growMutated() {
    final hash = _mutatedHash = Int32List(_mutatedHash.length * 2);
    final mask = hash.length - 1;
    for (var i = 0; i < _mutatedSets.length; i++) {
      var slot = _keyHash(_mutatedKeys[i] ^ _mutatedSets[i]._e) & mask;
      while (hash[slot] != 0) {
        slot = (slot + 1) & mask;
      }
      hash[slot] = i + 1;
    }
  }

  /// Encodes the values noted for the bytes ([noteMutated]).
  void encodePending() => _encodeMutated();

  void _encodeMutated() {
    for (var i = 0; i < _mutatedSets.length; i++) {
      _mutatedSets[i]._reencode(_mutatedKeys[i]);
    }
    _mutatedSets.clear();
    _mutatedHash.fillRange(0, _mutatedHash.length, 0);
  }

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

  /// The slots of each store. A store gets six once readers may attach
  /// ([_PropRowsTables.takeTables]), as many as the UI's and the build's
  /// readers hold at most and one for the writer's next frame
  /// ([PropsReader.keepMost]).
  int slots = 2;

  /// The sets' store keys and names by entity, which a store's readers
  /// get ([PropTables]).
  final keyOf = <String?>[];
  final nameOf = <String?>[];
  final setIdOf = <int>[];

  /// The changes for the readers since the last [_PropRowsTables.takeTables].
  /// They are kept from the first call on, and a new store sends all.
  bool _tablesOn = false, _storeNew = true;

  /// Whether the store notes the changes that its readers get.
  bool get tablesOn => _tablesOn;

  /// The keys written or removed and the sets changed since the last
  /// tables, each once, and the take that last noted each.
  var _touchedCrcs = Int64List(64);
  int _touchedN = 0;
  var _touchedAt = Int32List(0);
  final _changedSets = <PropSet>[];
  var _changedAt = Int32List(0);
  int _takes = 1;

  /// The store's structure clock and snapshot reads, summed, at the last
  /// tables.
  int _structAt = 0;

  /// Notes a write or removal of [crc] for the next tables.
  void noteTouched(int crc) {
    final k = PropKeys.of(crc);
    if (k >= _touchedAt.length) {
      // alloc: more keys than noted before
      _touchedAt = Int32List(k * 2 + 64)
        ..setRange(0, _touchedAt.length, _touchedAt);
    }
    if (_touchedAt[k] == _takes) return;
    _touchedAt[k] = _takes;
    if (_touchedN == _touchedCrcs.length) {
      // alloc: more keys written in a frame than before
      _touchedCrcs = Int64List(_touchedN * 2)
        ..setRange(0, _touchedN, _touchedCrcs);
    }
    _touchedCrcs[_touchedN++] = crc;
  }

  /// Notes a change of [s] for the next tables.
  void noteChanged(PropSet s) {
    final e = s._e;
    if (e >= _changedAt.length) {
      // alloc: more sets than noted before
      _changedAt = Int32List(e * 2 + 64)
        ..setRange(0, _changedAt.length, _changedAt);
    }
    if (_changedAt[e] == _takes) return;
    _changedAt[e] = _takes;
    _changedSets.add(s);
  }

  final _madeIds = <int>[], _goneIds = <int>[], _freshStrings = <int>[];
  int _typesSent = 0;

  // alloc-cold: a store and its tables
  void _make() {
    _w = FrameWriter.create(
      propsSchema,
      capacity: _capacity,
      pools: _pools,
      slots: slots,
    );
    _t = PropsTables(_w);
    _memory.writer = _w;
    _makeViews();
    if (slots > 2) {
      // The store's own reader of its last published slot, which a store
      // made again when every slot is held copies from.
      final self = _self = FrameReader.attach(propsSchema, _w.describe());
      _selfT = PropsTables(self);
      _selfBits = self.poolViews(2).i64();
      self.listen(_onSelf);
    } else {
      _self = null;
      _selfT = null;
    }
    stores++;
    _storeNew = true;
    // The writes land in the open frame, which [publish] publishes.
    _w.begin(frame = 1);
    open = true;
    _entryWords = _w.layout.slots.entryWords;
    _poolData = _w.layout.poolData;
    values = List<PropValue?>.filled(_pools['PropRecords.crc']!, null);
    found = List<PropValue?>.filled(_pools['PropFound.crc']!, null);
    final e = _w.spawn();
    _t.propIndex
      ..add(e)
      ..resizeEntries(e, 1);
    empty = _t.propIndex.entriesOffset(e);
    _bind();
  }

  FrameReader? _self;
  PropsTables? _selfT;
  List<Int64List> _selfBits = const [];
  static void _onSelf(int frame) {}

  /// The views of each slot's pools, made once per store.
  var _crcs = <Int64List>[], _infos = <Uint32List>[];
  var _bits = <Int64List>[], _floats = <Float64List>[];
  var _indexes = <Int32List>[], _parents = <Int32List>[];
  var _foundCrcs = <Int64List>[], _owners = <Int32List>[];
  var _hashes = <Int32List>[];
  var _byteViews = <Uint8List>[];

  // alloc-cold: the views of a store's slots
  void _makeViews() {
    List<Int64List> pairs(int pool) => [
      for (final v in _w.poolViews(pool).u32())
        v.buffer.asInt64List(v.offsetInBytes, v.length >> 1),
    ];
    _crcs = pairs(0);
    _infos = _w.poolViews(1).u32();
    _bits = _w.poolViews(2).i64();
    _floats = _w.poolViews(2).f64();
    _indexes = _w.poolViews(3).i32();
    _parents = _w.poolViews(4).i32();
    _foundCrcs = pairs(5);
    _owners = _w.poolViews(6).i32();
    _hashes = _w.poolViews(7).i32();
    _byteViews = _w.poolViews(8).u8();
  }

  /// Binds the views of the open frame's slot.
  void _bind() {
    final s = _w.slot;
    crc = _crcs[s];
    info = _infos[s];
    wordBits = _bits[s];
    wordFloats = _floats[s];
    index = _indexes[s];
    parentIds = _parents[s];
    foundCrc = _foundCrcs[s];
    foundOwner = _owners[s];
    foundSlots = _hashes[s];
    bytes = _byteViews[s];
  }

  /// Publishes the open frame and begins the next one. The writer copies
  /// into the next frame's slot only the pages that a write stamped. A
  /// begin that finds every slot held leaves no frame open.
  void publish() {
    if (!open) {
      if (!_w.begin(frame + 1)) {
        slotWaits++;
        return;
      }
      frame++;
      open = true;
      _bind();
      return;
    }
    _encodeMutated();
    _w.publish();
    published++;
    _memory.closeDue(published);
    open = _w.begin(++frame);
    if (open) {
      // A slot's first begin in a store copies the whole store.
      if (_w.copiedBytes < _w.layout.size) {
        copiedTotal += _w.copiedBytes;
        copiedFrames++;
      }
      _bind();
      return;
    }
    // Readers that have not run since hold every slot. The slot just
    // published goes into a new store with free slots, which the readers
    // attach to with the next frame's tables.
    frame--;
    slotWaits++;
    _remake(fromSelf: true);
  }

  /// Stamps the pages of the elements [from] to [to] of pool [pool], each
  /// [bytes] long, which a write in place changed, and marks [id]'s
  /// component of [table] changed.
  void stamped(Table table, int pool, int bytes, int id, int from, int to) {
    if (to <= from) return;
    final l = table.locations[id];
    final e = (l >>> 32) * _entryWords;
    final base = _poolData[pool];
    var at = base + from * bytes;
    final end = base + to * bytes;
    while (true) {
      table.poolChanged(e, l, id, at);
      at = ((at >> chunkShift) + 1) << chunkShift;
      if (at >= end) return;
    }
  }

  /// [stamped] for the value words [from] to [to] of [id].
  @pragma('vm:prefer-inline')
  void stampWords(int id, int from, int to) =>
      stamped(_t.propRecords, 2, 8, id, from, to);

  /// [stamped] for the parents [from] to [to] of [id].
  @pragma('vm:prefer-inline')
  void stampParents(int id, int from, int to) =>
      stamped(_t.propParents, 4, 4, id, from, to);

  /// [stamped] for the answers' owners [from] to [to] of [id].
  @pragma('vm:prefer-inline')
  void stampOwners(int id, int from, int to) =>
      stamped(_t.propFound, 6, 4, id, from, to);

  /// [stamped] for the answers' hash slots [from] to [to] of [id].
  @pragma('vm:prefer-inline')
  void stampHash(int id, int from, int to) =>
      stamped(_t.propFound, 7, 4, id, from, to);

  /// [stamped] for the bytes [from] to [to] of [id].
  @pragma('vm:prefer-inline')
  void stampBytes(int id, int from, int to) =>
      stamped(_t.propBytes, 8, 1, id, from, to);

  /// The first byte of [id]'s encoded values.
  int bytesOf(int id) => _t.propBytes.dataOffset(id);

  /// Gives [id] a range of [cap] bytes, which keeps the bytes it had. The
  /// store is made again when the pool has no room.
  void reserveBytes(int id, int cap) {
    if (!_t.propBytes.has(id)) _t.propBytes.add(id);
    if (!_w.fitsPool(8, id, cap)) _remake(bytes: _room('PropBytes.data', cap));
    _t.propBytes.resizeData(id, cap);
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
    if (_tablesOn) _freshStrings.add(id);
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
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(capacity: _capacity * 2);
    }
    final id = _w.spawn();
    _t.props.add(id);
    _t.propParents.add(id);
    _t.propFound.add(id);
    _t.props
      ..setFoundStruct(id, -1)
      ..setDeepClock(id, -1);
    // alloc: once per set
    _gone.attach(set, id, detach: set);
    while (_setRefs.length <= id) {
      _setRefs.add(null);
    }
    // alloc: once per set
    _setRefs[id] = WeakReference(set);
    _noteSet(id, set.id, set.storeKey, set.name);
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
  }

  /// Makes the store again when a pool has no room for [id]'s ranges.
  void _fit(int id, int cap, int slots) {
    final fits =
        _w.fitsPool(0, id, cap) &&
        _w.fitsPool(1, id, cap) &&
        _w.fitsPool(2, id, cap) &&
        _w.fitsPool(3, id, slots);
    if (fits) return;
    _remake(
      records: _room('PropRecords.crc', cap),
      entries: _room('PropIndex.entries', slots),
    );
  }

  /// Twice the size of pool [name] that has room for a range of [n].
  int _room(String name, int n) {
    var size = _pools[name]!;
    while (size < n * 4) {
      size *= 2;
    }
    return size * 2;
  }

  /// Sets [id]'s parents to [n] entities, which the caller writes. The
  /// store is made again when the pool has no room.
  void resizeParents(int id, int n) {
    if (!_w.fitsPool(4, id, n)) _remake(parents: _room('PropParents.ids', n));
    _t.propParents.resizeIds(id, n);
  }

  /// Gives [id] room for [cap] answers with [used] of them held and [slots]
  /// empty slots. A range that moves keeps its answers.
  void reserveFound(int id, int cap, int used, int slots) {
    final fits =
        _w.fitsPool(5, id, cap) &&
        _w.fitsPool(6, id, cap) &&
        _w.fitsPool(7, id, slots);
    if (!fits) {
      _remake(
        found: _room('PropFound.crc', cap),
        foundSlots: _room('PropFound.hash', slots),
      );
    }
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
    _noteGone(id);
  }

  // alloc-cold: a store too small
  void _remake({
    int? capacity,
    int? records,
    int? entries,
    int? parents,
    int? found,
    int? foundSlots,
    int? bytes,
    bool fromSelf = false,
  }) {
    final self = _self;
    if (fromSelf && (self == null || self.slot < 0)) {
      throw StateError('The property store has no frame open and no slot.');
    }
    // From the store's open frame, or from its last published slot when
    // no frame is open.
    final oldWriter = _w;
    final FrameStore old = fromSelf ? self! : _w;
    final oldT = fromSelf ? _selfT! : _t;
    final oldValues = values, oldFound = this.found;
    if (capacity != null) _capacity = capacity;
    if (records != null) {
      _pools['PropRecords.crc'] = records;
      _pools['PropRecords.info'] = records;
      _pools['PropRecords.words'] = records;
    }
    if (entries != null) _pools['PropIndex.entries'] = entries;
    if (parents != null) _pools['PropParents.ids'] = parents;
    if (found != null) {
      _pools['PropFound.crc'] = found;
      _pools['PropFound.owner'] = found;
    }
    if (foundSlots != null) _pools['PropFound.hash'] = foundSlots;
    if (bytes != null) _pools['PropBytes.data'] = bytes;
    final hw = old.highWater;
    final oldBits = fromSelf ? _selfBits[self!.slot] : wordBits;
    _make();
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
      _copySet(oldT, id);
      _copyParents(oldT, id);
      _copyFound(oldT, oldFound, id);
      if (oldT.propRecords.has(id)) _copyRecords(oldT, oldValues, oldBits, id);
      if (oldT.propBytes.has(id)) _copyBytes(oldT, id);
    }
    for (final id in dead) {
      _w.despawn(id);
    }
    gen++;
    self?.close();
    // A reader reads the old store until it binds a frame of this one.
    _memory.retire(oldWriter, _tablesOn ? published + 8 : null);
  }

  void _copySet(PropsTables old, int id) {
    final o = old.props;
    _t.props
      ..add(id)
      ..setFlags(id, o.flags(id))
      ..setTarget(id, o.target(id))
      ..setStamp(id, o.stamp(id))
      ..setDeepMemo(id, o.deepMemo(id))
      ..setDeepClock(id, o.deepClock(id))
      ..setClean(id, o.clean(id))
      ..setFoundStruct(id, o.foundStruct(id))
      ..setFoundSnaps(id, o.foundSnaps(id));
  }

  void _copyParents(PropsTables old, int id) {
    final o = old.propParents, n = o.idsLength(id), p0 = o.idsOffset(id);
    _t.propParents
      ..add(id)
      ..resizeIds(id, n);
    final at = parentsOf(id);
    parentIds.setRange(at, at + n, o.idsData, p0);
    stampParents(id, at, at + n);
  }

  void _copyFound(PropsTables old, List<PropValue?> oldFound, int id) {
    final o = old.propFound;
    final used = o.crcLength(id), slots = o.hashLength(id);
    _t.propFound.add(id);
    _reserveFound(id, slots >> 1, used, slots);
    final c0 = o.crcOffset(id), w0 = o.ownerOffset(id), s0 = o.hashOffset(id);
    final to = foundOf(id);
    for (var i = 0; i < used; i++) {
      _t.propFound
        ..setCrc(id, i, 0, o.crcData[c0 + 2 * i])
        ..setCrc(id, i, 1, o.crcData[c0 + 2 * i + 1])
        ..setOwner(id, i, o.ownerData[w0 + i]);
    }
    final st = foundSlotsOf(id);
    foundSlots.setRange(st, st + slots, o.hashData, s0);
    stampHash(id, st, st + slots);
    found.setRange(to, to + used, oldFound, c0 >> 1);
  }

  void _copyBytes(PropsTables old, int id) {
    final o = old.propBytes, n = o.dataLength(id), b0 = o.dataOffset(id);
    _t.propBytes
      ..add(id)
      ..resizeData(id, n);
    final at = bytesOf(id);
    bytes.setRange(at, at + n, o.dataData, b0);
    stampBytes(id, at, at + n);
  }

  void _copyRecords(
    PropsTables old,
    List<PropValue?> oldValues,
    Int64List oldBits,
    int id,
  ) {
    final oldRecords = old.propRecords, oldIndex = old.propIndex;
    final r = _t.propRecords, x = _t.propIndex;
    r.add(id);
    x.add(id);
    final used = oldRecords.crcLength(id);
    final slots = oldIndex.entriesLength(id);
    // The new store has at least the old one's room and takes the ranges
    // without gaps. Each one fits.
    _reserve(id, slots >> 1, used, slots);
    final c0 = oldRecords.crcOffset(id), i0 = oldRecords.infoOffset(id);
    final w0 = oldRecords.wordsOffset(id);
    final oc = oldRecords.crcData, oi = oldRecords.infoData;
    final wt = wordsOf(id);
    for (var i = 0; i < used; i++) {
      r
        ..setCrc(id, i, 0, oc[c0 + 2 * i])
        ..setCrc(id, i, 1, oc[c0 + 2 * i + 1]);
      for (var k = 0; k < _infoWords; k++) {
        r.setInfo(id, i, k, oi[i0 + _infoWords * i + k]);
      }
    }
    // The words go as bits, which keeps a double's bits.
    wordBits.setRange(wt, wt + used * _wordsPer, oldBits, w0);
    stampWords(id, wt, wt + used * _wordsPer);
    final x0 = oldIndex.entriesOffset(id), ox = oldIndex.entriesData;
    for (var s = 0; s < slots; s++) {
      final v = ox[x0 + s];
      if (v != 0) x.setEntries(id, s, v);
    }
    final from = c0 >> 1, to = recordOf(id);
    values.setRange(to, to + used, oldValues, from);
  }
}

/// The native memory of a store of rows, which the finalizer frees when
/// the store is let go.
final class _RowsMemory {
  FrameWriter? writer;

  /// The stores made again that readers may still read, each with the
  /// count of published frames at which it closes.
  final retired = <(FrameWriter, int)>[];

  /// Closes [w] at [at] published frames, or now when [at] is null.
  // alloc-cold: a store too small
  void retire(FrameWriter w, int? at) {
    if (at == null) {
      _close(w);
    } else {
      retired.add((w, at));
    }
  }

  /// Closes the retired stores due at [published] frames.
  void closeDue(int published) {
    for (var i = retired.length - 1; i >= 0; i--) {
      final (w, at) = retired[i];
      if (at > published) continue;
      retired.removeAt(i);
      _close(w);
    }
  }

  void free() {
    for (final (w, _) in retired) {
      _close(w);
    }
    retired.clear();
    if (writer case final w?) _close(w);
  }

  /// A reader that never detaches keeps the store's slots, which only
  /// costs their memory.
  static void _close(FrameWriter w) {
    // alloc: a store closes, once per store made again
    unawaited(w.close().catchError((Object _) {}));
  }
}
