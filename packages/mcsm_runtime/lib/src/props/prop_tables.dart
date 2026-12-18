// The changes of the property store's own store that its readers need
// beside the rows.
part of 'property_store.dart';

/// The table changes of a published property store since the last frame,
/// which its readers apply in frame order. A [descriptor] starts a new
/// store, the [store]th made. Its readers drop what they had and the
/// tables then hold every set, type name and String.
final class PropTables {
  const PropTables({
    this.descriptor,
    this.store = 0,
    this.sets = const [],
    this.ids = const [],
    this.keys = const [],
    this.names = const [],
    this.gone = const [],
    this.firstType = 0,
    this.types = const [],
    this.stringIds = const [],
    this.strings = const [],
    this.marked = const [],
    this.changed = const [],
    this.structMoved = false,
  });

  final StoreDescriptor? descriptor;
  final int store;

  /// The sets made, each entity with its set's id ([PropSet.id]), its store
  /// key (null for a detached set) and its name at the same place in [ids],
  /// [keys] and [names].
  final List<int> sets;
  final List<int> ids;
  final List<String?> keys;
  final List<String> names;

  /// The entities of the sets let go, applied before [sets].
  final List<int> gone;

  /// The type names added, the first with the id [firstType].
  final int firstType;
  final List<String> types;

  /// The Strings that took an id, each id with its String at the same
  /// place in [strings].
  final List<int> stringIds;
  final List<String> strings;

  /// The crc64s of the keys written or removed in any set since the last
  /// tables, each once.
  final List<int> marked;

  /// The entities of the sets changed since the last tables and of every
  /// set that inherits from one of them, each once.
  final List<int> changed;

  /// A change of any set's parents or keys wholesale, or a snapshot's read,
  /// which may move every inherited value.
  final bool structMoved;
}

extension _PropRowsTables on _PropRows {
  void _noteSet(int id, int setId, String? key, String name) {
    while (keyOf.length <= id) {
      keyOf.add(null);
      nameOf.add(null);
      setIdOf.add(0);
    }
    keyOf[id] = key;
    nameOf[id] = name;
    setIdOf[id] = setId;
    if (_tablesOn) _madeIds.add(id);
  }

  void _noteGone(int id) {
    keyOf[id] = null;
    nameOf[id] = null;
    if (_tablesOn) _goneIds.add(id);
  }

  /// The changes since the last call, null when none. The first call and
  /// the first after the store was made again send the store whole.
  PropTables? takeTables(int struct) {
    if (!_tablesOn || _storeNew) {
      _structAt = struct;
      _endTake();
      return _whole();
    }
    if (_madeIds.isEmpty &&
        _goneIds.isEmpty &&
        _freshStrings.isEmpty &&
        _typesSent == types.length &&
        _touchedN == 0 &&
        _changedSets.isEmpty &&
        struct == _structAt) {
      return null;
    }
    final moved = struct != _structAt;
    _structAt = struct;
    return _changes(moved);
  }

  /// Ends a take: the noted keys and sets go.
  void _endTake() {
    _touchedN = 0;
    _changedSets.clear();
    _takes++;
  }

  /// The changed sets and the sets that inherit from them, as entities.
  // alloc-cold: a frame that changed sets
  List<int> _changedTree() {
    final out = <int>[];
    for (var i = 0; i < _changedSets.length; i++) {
      final s = _changedSets[i];
      out.add(s._e);
      for (final c in s._children) {
        if (_changedAt.length > c._e && _changedAt[c._e] == _takes) continue;
        noteChanged(c);
      }
    }
    return out;
  }

  // alloc-cold: a frame that made or let go of sets, took type names or
  // Strings or wrote keys
  PropTables _changes(bool moved) {
    final changed = _changedTree();
    final out = PropTables(
      marked: Int64List.fromList(_touchedCrcs.sublist(0, _touchedN)),
      changed: changed,
      structMoved: moved,
      store: stores,
      sets: [..._madeIds],
      ids: [for (final id in _madeIds) setIdOf[id]],
      keys: [for (final id in _madeIds) keyOf[id]],
      names: [for (final id in _madeIds) nameOf[id] ?? ''],
      gone: [..._goneIds],
      firstType: _typesSent,
      types: types.sublist(_typesSent),
      stringIds: [
        for (final id in _freshStrings)
          if (strings[id] != null) id,
      ],
      strings: [
        for (final id in _freshStrings)
          if (strings[id] case final s?) s,
      ],
    );
    _madeIds.clear();
    _goneIds.clear();
    _freshStrings.clear();
    _typesSent = types.length;
    _endTake();
    return out;
  }

  // alloc-cold: a new store's tables
  PropTables _whole() {
    if (slots < 6) {
      slots = 6;
      _remake();
      // The values of the object form go into the bytes from now on.
      for (final ref in _setRefs) {
        ref?.target?._encodeBytes();
      }
    }
    _tablesOn = true;
    _storeNew = false;
    _madeIds.clear();
    _goneIds.clear();
    _freshStrings.clear();
    _typesSent = types.length;
    final ids = [
      for (var id = 1; id < nameOf.length; id++)
        if (nameOf[id] != null) id,
    ];
    return PropTables(
      descriptor: _w.describe(),
      store: stores,
      sets: ids,
      ids: [for (final id in ids) setIdOf[id]],
      keys: [for (final id in ids) keyOf[id]],
      names: [for (final id in ids) nameOf[id]!],
      types: [...types],
      stringIds: [
        for (var i = 0; i < strings.length; i++)
          if (strings[i] != null) i,
      ],
      strings: [...strings.nonNulls],
    );
  }
}
