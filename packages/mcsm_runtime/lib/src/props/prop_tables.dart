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
  PropTables? takeTables() {
    if (!_tablesOn || _storeNew) return _whole();
    if (_madeIds.isEmpty &&
        _goneIds.isEmpty &&
        _freshStrings.isEmpty &&
        _typesSent == types.length) {
      return null;
    }
    return _changes();
  }

  // alloc-cold: a frame that made or let go of sets or took type names or
  // Strings
  PropTables _changes() {
    final out = PropTables(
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
