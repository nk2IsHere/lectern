import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'sim.g.dart';
import 'store_tables.dart';

/// A reader of the sim's frame store on another isolate. It attaches to
/// each store that a frame's tables start, keeps the names of the entities
/// and the string table, and holds the newest slot that the sim published
/// until the next one arrives.
final class SimStoreReader {
  FrameReader? _reader;
  SimTables? _tables;

  /// The lower-cased agent name of each entity, null for a free id.
  final names = <String?>[];
  final _idOf = <String, int>{};

  /// The string table by id, '' at 0.
  final strings = <String>[''];

  /// Stores attached so far.
  int attaches = 0;

  /// The reader of the store, null before the first.
  FrameReader? get reader => _reader;

  /// The tables of the store, null before the first.
  SimTables? get tables => _tables;

  /// The entity of the lower-cased agent name [name], or -1.
  int idOf(String name) => _idOf[name] ?? -1;

  /// Applies a frame's table changes. A new store comes first, then the
  /// entities despawned and spawned, then the strings added.
  void apply(StoreTables? t) {
    if (t == null) return;
    if (t.descriptor case final d?) _attach(d);
    for (final id in t.despawned) {
      if (id < names.length) _idOf.remove(names[id]);
      if (id < names.length) names[id] = null;
    }
    for (var i = 0; i < t.spawned.length; i++) {
      final id = t.spawned[i], name = t.names[i];
      while (names.length <= id) {
        names.add(null);
      }
      names[id] = name;
      _idOf[name] = id;
    }
    if (t.strings.isNotEmpty) {
      if (t.firstString != strings.length) {
        throw StateError(
          'The sim store sent strings from id ${t.firstString}; the reader '
          'has ${strings.length}.',
        );
      }
      strings.addAll(t.strings);
    }
  }

  // alloc-cold: a store attached at its start
  void _attach(StoreDescriptor d) {
    close();
    final r = _reader = FrameReader.attach(simSchema, d);
    _tables = SimTables(r);
    r.listen(_held);
    names.clear();
    _idOf.clear();
    strings
      ..clear()
      ..add('');
    attaches++;
  }

  static void _held(int frame) {}

  /// Detaches from the store.
  void close() {
    _reader?.close();
    _reader = null;
    _tables = null;
  }
}
