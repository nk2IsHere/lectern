// The sim's memos of the property sets: the memo of each set's deep version
// and the answers of its parents, in a store of their own.
part of 'property_store.dart';

/// Only the sim reads the memos, and reads write them. In the published
/// store their pages changed every frame and were copied forward into the
/// next slot. Their store keeps one frame open and is never published, so
/// its writes stamp pages that nothing copies. A set's entity has the same
/// id in both stores: every spawn and despawn goes to both.
extension _PropRowsMemo on _PropRows {
  // alloc-cold: once per property store and per memos' store too small
  void _makeMemo() {
    final w = _mw = FrameWriter.create(
      propsMemoSchema,
      capacity: _capacity,
      pools: _memoPools,
      slots: 2,
    );
    _m = PropsMemoTables(w);
    _memory.memoWriter = w;
    w.begin(1);
    found = List<PropValue?>.filled(_memoPools['PropFound.crc']!, null);
    final s = w.slot;
    final c = w.poolViews(0).u32()[s];
    foundCrc = c.buffer.asInt64List(c.offsetInBytes, c.length >> 1);
    foundOwner = w.poolViews(1).i32()[s];
    foundSlots = w.poolViews(2).i32()[s];
    // Entity 0 is the empty index's in the published store.
    w.spawn();
  }

  /// Gives the set [id] its memos, which hold nothing yet.
  void _spawnMemo(int id) {
    final got = _mw.spawn();
    assert(got == id, 'memo entity $got for set $id');
    _m.memo
      ..add(id)
      ..setFoundStruct(id, -1)
      ..setDeepClock(id, -1);
    _m.propFound.add(id);
  }

  /// Makes the memos' store again with the store's capacity and the pools'
  /// sizes, with every set's memos and answers.
  // alloc-cold: a store too small
  void _remakeMemo() {
    final old = _mw, oldM = _m, oldFound = found;
    final hw = old.highWater;
    _makeMemo();
    final dead = <int>[];
    for (var id = 1; id < hw; id++) {
      final got = _mw.spawn();
      assert(got == id);
      if (!old.isAlive(id)) {
        dead.add(id);
        continue;
      }
      final o = oldM.memo;
      _m.memo
        ..add(id)
        ..setDeepMemo(id, o.deepMemo(id))
        ..setDeepClock(id, o.deepClock(id))
        ..setClean(id, o.clean(id))
        ..setFoundStruct(id, o.foundStruct(id))
        ..setFoundSnaps(id, o.foundSnaps(id));
      _copyFound(oldM, oldFound, id);
    }
    for (final id in dead) {
      _mw.despawn(id);
    }
    gen++;
    _memory.retire(old, null);
  }

  void _copyFound(PropsMemoTables old, List<PropValue?> oldFound, int id) {
    final o = old.propFound;
    final used = o.crcLength(id), slots = o.hashLength(id);
    _m.propFound.add(id);
    _reserveFound(id, slots >> 1, used, slots);
    final c0 = o.crcOffset(id), w0 = o.ownerOffset(id), s0 = o.hashOffset(id);
    final to = foundOf(id);
    for (var i = 0; i < used; i++) {
      _m.propFound
        ..setCrc(id, i, 0, o.crcData[c0 + 2 * i])
        ..setCrc(id, i, 1, o.crcData[c0 + 2 * i + 1])
        ..setOwner(id, i, o.ownerData[w0 + i]);
    }
    final st = foundSlotsOf(id);
    foundSlots.setRange(st, st + slots, o.hashData, s0);
    found.setRange(to, to + used, oldFound, c0 >> 1);
  }

  /// Gives [id] room for [cap] answers with [used] of them held and [slots]
  /// empty slots. A range that moves keeps its answers.
  void reserveFound(int id, int cap, int used, int slots) {
    final fits =
        _mw.fitsPool(0, id, cap) &&
        _mw.fitsPool(1, id, cap) &&
        _mw.fitsPool(2, id, slots);
    if (!fits) {
      _memoPools['PropFound.crc'] = _memoPools['PropFound.owner'] = _memoRoom(
        'PropFound.crc',
        cap,
      );
      _memoPools['PropFound.hash'] = _memoRoom('PropFound.hash', slots);
      _remakeMemo();
    }
    _reserveFound(id, cap, used, slots);
  }

  /// Twice the size of the memos' pool [name] that has room for [n].
  int _memoRoom(String name, int n) {
    var size = _memoPools[name]!;
    while (size < n * 4) {
      size *= 2;
    }
    return size * 2;
  }

  void _reserveFound(int id, int cap, int used, int slots) {
    _m.propFound
      ..resizeCrc(id, cap)
      ..resizeOwner(id, cap)
      ..resizeCrc(id, used)
      ..resizeOwner(id, used)
      ..resizeHash(id, 0)
      ..resizeHash(id, slots);
  }

  /// Writes answer [i] of [id]: [crc] and its [owner].
  void writeFound(int id, int i, int crc, int owner) {
    _m.propFound
      ..setCrc(id, i, 0, crc & 0xFFFFFFFF)
      ..setCrc(id, i, 1, crc >>> 32)
      ..setOwner(id, i, owner);
  }

  /// Sets [id]'s count of answers to [used].
  void resizeFound(int id, int used) {
    _m.propFound
      ..resizeCrc(id, used)
      ..resizeOwner(id, used);
  }

  /// The first answer of [id] in the found crc pool.
  int foundOf(int id) => _m.propFound.crcOffset(id) >> 1;

  /// The first owner of [id]'s answers.
  int ownersOf(int id) => _m.propFound.ownerOffset(id);

  /// The first slot of [id]'s answers' index.
  int foundSlotsOf(int id) => _m.propFound.hashOffset(id);

  /// [id]'s count of answers.
  int foundCount(int id) => _m.propFound.crcLength(id);

  /// [id]'s room for answers.
  int foundSlotCount(int id) => _m.propFound.hashLength(id);
}
