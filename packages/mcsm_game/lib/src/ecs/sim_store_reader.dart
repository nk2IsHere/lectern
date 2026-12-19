import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart' show lowerName;
import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../sim/packed_pose.dart' show PoseBinder;
import 'sim.g.dart';
import 'store_tables.dart';

/// True unless `MCSM_ECS=off`, which turns the sim's frame store and its
/// reads off.
final simStoreOn = Platform.environment['MCSM_ECS'] != 'off';

/// A reader of the sim's frame store on another isolate. It attaches to
/// each store that a frame's tables start, keeps the names of the entities
/// and the string table, and keeps each slot that the sim published until
/// [bind] binds the slot of the frame that its replica applies.
final class SimStoreReader {
  FrameReader? _reader;
  SimTables? _tables;

  /// The lower-cased agent name of each entity, null for a free id.
  final names = <String?>[];
  final _idOf = <String, int>{};

  /// The entity of each agent key and the agent key of each entity, -1 for
  /// none.
  var _idOfKey = Int32List(0);
  final _keyOf = <int>[];

  /// The string table by id, '' at 0.
  final strings = <String>[''];

  /// The joint names of the skeletons of the store's poses by id.
  var skeletons = PoseBinder();

  /// Stores attached so far.
  int attaches = 0;

  /// Moves with each store attached and each entity spawned or despawned.
  /// An entity found by name holds while it is the same.
  int serial = 0;

  /// Frames bound, and frames without a slot to bind. The sim wrote none
  /// for such a frame or its slot had not arrived.
  int bound = 0, missed = 0;

  /// Whether the slot bound last was copied from the slot bound before it.
  /// Its change logs then hold every change since that slot.
  bool continuous = false;

  /// The frame of the slot bound before the one bound last, -1 for none or
  /// for another store.
  int boundBefore = -1;

  /// The reader of the store, null before the first.
  FrameReader? get reader => _reader;

  /// The tables of the store, null before the first.
  SimTables? get tables => _tables;

  /// The entity of the lower-cased agent name [name], or -1.
  int idOf(String name) => _idOf[name] ?? -1;

  /// The entity of agent [agent] (any spelling) that is live in the bound
  /// slot, or -1.
  int liveIdOf(String agent) {
    final r = _reader;
    if (r == null || r.slot < 0) return -1;
    final id = _idOf[lowerName(agent)] ?? -1;
    return id >= 0 && r.isAlive(id) ? id : -1;
  }

  /// The entity of the agent key [key], or -1.
  int idOfKey(int key) =>
      key >= 0 && key < _idOfKey.length ? _idOfKey[key] : -1;

  /// The entity of the agent key [key] that is live in the bound slot, or
  /// -1.
  int liveIdOfKey(int key) {
    final r = _reader;
    if (r == null || r.slot < 0) return -1;
    final id = idOfKey(key);
    return id >= 0 && r.isAlive(id) ? id : -1;
  }

  /// Applies a frame's table changes once. A new store comes first, then
  /// the entities despawned and spawned, then the strings added.
  void apply(StoreTables? t) {
    if (t == null || identical(t, _applied)) return;
    _applied = t;
    if (t.descriptor case final d?) _attach(d);
    if (t.despawned.isNotEmpty || t.spawned.isNotEmpty) serial++;
    for (final id in t.despawned) {
      if (id >= names.length) continue;
      _idOf.remove(names[id]);
      names[id] = null;
      final key = _keyOf[id];
      if (key >= 0 && key < _idOfKey.length) _idOfKey[key] = -1;
      _keyOf[id] = -1;
    }
    for (var i = 0; i < t.spawned.length; i++) {
      final id = t.spawned[i], name = t.names[i], key = t.keys[i];
      while (names.length <= id) {
        names.add(null);
        _keyOf.add(-1);
      }
      names[id] = name;
      _idOf[name] = id;
      _keyOf[id] = key;
      if (key >= _idOfKey.length) _growKeys(key);
      _idOfKey[key] = id;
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
    if (t.skeletons.isNotEmpty) skeletons.addSkeletons(t.skeletons);
  }

  StoreTables? _applied;

  // alloc-cold: a higher agent key than any before, at a spawn
  void _growKeys(int key) {
    final had = _idOfKey.length, n = key + 1 > had * 2 ? key + 1 : had * 2;
    _idOfKey = Int32List(n)
      ..setRange(0, had, _idOfKey)
      ..fillRange(had, n, -1);
  }

  /// Returns true when the slot of store frame [frame] is bound or kept.
  bool has(int frame) {
    final r = _reader;
    if (r == null || frame == 0) return false;
    return r.slot >= 0 && r.frame == frame || r.keeps(frame);
  }

  // alloc-cold: a wait after a store's attach
  /// Waits until the slot of store frame [frame] has arrived, at most
  /// [timeout]. A store attached with a frame's tables gets its slots some
  /// time after the frame. Returns false at the timeout.
  Future<bool> arrival(int frame, Duration timeout) async {
    final sw = Stopwatch()..start();
    while (!has(frame)) {
      if (sw.elapsed > timeout) return false;
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return true;
  }

  /// Binds the slot of store frame [frame]. Returns false when [frame] is 0,
  /// as the sim wrote no slot then, or when its slot has not arrived. The
  /// slot bound before then stays bound.
  bool bind(int frame) {
    final r = _reader;
    if (r == null || frame == 0) {
      missed++;
      return false;
    }
    if (r.slot >= 0 && r.frame == frame) return true;
    final before = r.slot >= 0 ? r.frame : -1;
    if (!r.bindFrame(frame)) {
      missed++;
      return false;
    }
    bound++;
    boundBefore = before;
    continuous = before >= 0 && r.prevFrame == before;
    return true;
  }

  // alloc-cold: a store attached at its start
  void _attach(StoreDescriptor d) {
    close();
    final r = _reader = FrameReader.attach(simSchema, d);
    _tables = SimTables(r);
    arrived = 0;
    r.listen(_kept, keep: true);
    names.clear();
    _idOf.clear();
    _keyOf.clear();
    _idOfKey.fillRange(0, _idOfKey.length, -1);
    strings
      ..clear()
      ..add('');
    skeletons = PoseBinder();
    attaches++;
    serial++;
    continuous = false;
    boundBefore = -1;
  }

  void _kept(int frame) => arrived = frame;

  /// The frame of the newest slot of the store that arrived, 0 for none.
  int arrived = 0;

  /// Whether the slot of [frame] may still arrive: a frame after the newest
  /// slot that arrived. A slot of an earlier frame that the reader does not
  /// keep went with a newer one, as the reader of a busy isolate keeps the
  /// newest slots, and comes no more.
  bool mayArrive(int frame) => frame > arrived;

  /// Detaches from the store.
  void close() {
    _reader?.close();
    _reader = null;
    _tables = null;
  }
}
