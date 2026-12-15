import 'dart:io' show Platform;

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

  /// Applies a frame's table changes once. A new store comes first, then
  /// the entities despawned and spawned, then the strings added.
  void apply(StoreTables? t) {
    if (t == null || identical(t, _applied)) return;
    _applied = t;
    if (t.descriptor case final d?) _attach(d);
    if (t.despawned.isNotEmpty || t.spawned.isNotEmpty) serial++;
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
    if (t.skeletons.isNotEmpty) skeletons.addSkeletons(t.skeletons);
  }

  StoreTables? _applied;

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
    continuous = before >= 0 && r.prevFrame == before;
    return true;
  }

  // alloc-cold: a store attached at its start
  void _attach(StoreDescriptor d) {
    close();
    final r = _reader = FrameReader.attach(simSchema, d);
    _tables = SimTables(r);
    r.listen(_kept, keep: true);
    names.clear();
    _idOf.clear();
    strings
      ..clear()
      ..add('');
    skeletons = PoseBinder();
    attaches++;
    serial++;
    continuous = false;
  }

  static void _kept(int frame) {}

  /// Detaches from the store.
  void close() {
    _reader?.close();
    _reader = null;
    _tables = null;
  }
}
