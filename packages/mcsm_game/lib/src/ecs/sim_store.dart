import 'dart:async';
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import '../scenes/scenes.dart';
import '../session/session.dart';
import 'sim.g.dart';
import 'store_tables.dart';

part 'sim_store_writes.dart';

/// The sim's frame store. It holds what the build isolate reads of each live
/// agent, written after each frame's extraction and published to its
/// readers. Each live agent name has one entity, and entity 0 is the
/// session.
///
/// A frame calls [notePose] for each pose that the world's delta sent, then
/// [write], then sends [lastFrame] and [takeTables] with its snapshot.
final class SimStore {
  SimStore(this.game, {this.checked = false});

  final GameSession game;

  /// Makes checked stores, whose slots that no one holds are poisoned.
  final bool checked;

  FrameWriter? _w;
  SimTables? _t;

  /// The frame of the last slot begun, across every store of the session.
  int _frame = 0;

  /// The frame of the slot that the last [write] published, 0 when it wrote
  /// none.
  int lastFrame = 0;

  /// Frames written, and frames that found every slot held and wrote
  /// nothing.
  int written = 0, skipped = 0;

  /// The counts as a log line.
  String get census =>
      'sim store: $written frames written, $skipped without a free slot, '
      '$stores stores, $_capacity entities, $_joints joint records';

  /// Stores made so far.
  int stores = 0;

  int _capacity = 0, _joints = 0, _absJoints = 0, _meshes = 0;

  /// The least entities and pool records of a store made.
  int leastCapacity = 64, leastJoints = 1024, leastMeshes = 256;

  /// Off, a store is made with the least sizes and doubles the size that
  /// runs out, without room for what the live names need.
  bool sizeByNeed = true;

  /// The sizes that the next store doubles, set by a write that found no
  /// room, and a store made again smaller after the live names fell to a
  /// quarter of its entities.
  bool _growCapacity = false, _growJoints = false, _growAbs = false;
  bool _growMeshes = false, _shrink = false;

  /// Every entity is written whole in the next frame.
  bool _full = true;

  /// The live agents' and the attachments' versions that the entities were
  /// last brought in step with.
  int _liveVersion = -1, _locationVersion = -1;
  bool _liveChanged = false;

  /// The entity of each agent key, -1 for none.
  var _idOfKey = Int32List(0);

  /// The agent that each entity's name finds, its lower-cased name, its
  /// agent key, its property set and that set's deep version when its keys
  /// were last read.
  var _agentOf = <GameAgent?>[];
  var _nameOf = <String?>[];
  var _keyOf = Int32List(0);
  var _setOf = <PropSet?>[];
  var _deep = Int64List(0);

  /// For each entity the stamp of the last walk over the live names that
  /// found it, a mark for an entity whose agent is new this frame, and the
  /// stamp of the last frame that found a chore moving it.
  var _seen = Int32List(0);
  var _fresh = Uint8List(0);
  var _movedAt = Int32List(0);
  int _gen = 0, _movedStamp = 0;

  /// The poses that the world's delta sent this frame, by lower-cased name,
  /// with 1 for an absolute pose in [_posedAbsolute].
  final _posed = KeptList<String>();
  var _posedAbsolute = Uint8List(64);

  /// The string table with ids from 1, and the strings added since the last
  /// [takeTables].
  final _strings = <String, int>{};
  final _newStrings = <String>[];
  int _firstNew = 1;

  /// A world matrix while it is made, and the anchor's parts it is made of.
  final _world = Matrix4.zero();
  final _turn = Quaternion.identity();
  final _at = Vector3.zero();
  static final _one = Vector3(1, 1, 1);

  /// The key marks' tick at the last read of the look keys, and the camera
  /// view last written.
  int _lookTick = 0;
  CameraView? _camera;

  late final _noteMoved_ = _noteMoved;

  /// The table changes since the last [takeTables].
  StoreDescriptor? _descriptor;
  final _despawned = <int>[];
  final _spawned = <int>[];
  final _names = <String>[];
  final _keys = <int>[];

  /// The id of each skeleton that a pose of the store met, for the session,
  /// and the joint names of the skeletons that the readers of the store do
  /// not have yet.
  final _skeletonIds = Map<SkeletonData, int>.identity();
  final _newSkeletons = <(int, List<String>)>[];

  /// Notes that the world's delta sent the pose of [agent] (lower-cased),
  /// its absolute pose with [absolute].
  void notePose(String agent, bool absolute) {
    final n = _posed.length;
    if (n == _posedAbsolute.length) {
      // alloc: more poses in a frame than in any frame before
      _posedAbsolute = Uint8List(n * 2)..setRange(0, n, _posedAbsolute);
    }
    _posedAbsolute[n] = absolute ? 1 : 0;
    _posed.add(agent);
  }

  /// Writes the frame into a new slot and publishes it. A frame that finds
  /// every slot held writes nothing, and the next one writes every entity.
  void write() {
    for (var attempt = 0; ; attempt++) {
      if (_w == null || _growing) _make();
      final w = _w!, t = _t!;
      if (!w.begin(++_frame)) {
        skipped++;
        lastFrame = 0;
        _full = true;
        _posed.clear();
        return;
      }
      if (w.highWater == 0) t.camera.add(w.spawn());
      final ok = _syncIfChanged(w, t) && _writeFrame(w, t);
      w.publish();
      if (ok) {
        written++;
        lastFrame = _frame;
        _full = false;
        _liveChanged = false;
        _posed.clear();
        _fresh.fillRange(0, _fresh.length, 0);
        return;
      }
      if (attempt == 40) _noRoom();
    }
  }

  bool get _growing =>
      _growCapacity || _growJoints || _growAbs || _growMeshes || _shrink;

  /// The table changes since the last call, or null when none.
  StoreTables? takeTables() {
    if (_descriptor == null &&
        _despawned.isEmpty &&
        _spawned.isEmpty &&
        _newStrings.isEmpty &&
        _newSkeletons.isEmpty) {
      return null;
    }
    return _tables();
  }

  // alloc-cold: the tables change at a store's start and at scene changes
  StoreTables _tables() {
    final out = StoreTables(
      descriptor: _descriptor,
      despawned: List.of(_despawned),
      spawned: List.of(_spawned),
      names: List.of(_names),
      keys: List.of(_keys),
      firstString: _firstNew,
      strings: List.of(_newStrings),
      skeletons: List.of(_newSkeletons),
    );
    _descriptor = null;
    _despawned.clear();
    _spawned.clear();
    _names.clear();
    _keys.clear();
    _newSkeletons.clear();
    _firstNew += _newStrings.length;
    _newStrings.clear();
    return out;
  }

  /// Ends the store. Its memory is freed once its readers have detached.
  void close() {
    final w = _w;
    _w = null;
    _t = null;
    if (w != null) unawaited(w.close().catchError((Object _) {}));
  }

  /// The id of string [s] in the table, added when new.
  int _str(String s) => _strings[s] ?? _addString(s);

  // alloc: a string's first id
  int _addString(String s) {
    final id = _strings.length + 1;
    _strings[s] = id;
    _newStrings.add(s);
    return id;
  }

  /// The id of skeleton [sk], numbered when a pose of the store meets it
  /// first.
  int _skeletonId(SkeletonData sk) => _skeletonIds[sk] ?? _addSkeleton(sk);

  // alloc-cold: a skeleton's first pose in the session
  int _addSkeleton(SkeletonData sk) {
    final id = _skeletonIds[sk] = _skeletonIds.length;
    _newSkeletons.add((id, sk.names));
    return id;
  }

  /// The entity of [agent] (any spelling), or -1.
  int _idOfName(String agent) {
    final k = game.slice.agentKey(agent);
    return k >= 0 && k < _idOfKey.length ? _idOfKey[k] : -1;
  }

  // alloc-cold: a store made at the first frame and when one is full
  /// Makes the store with room for half as much again as the live names
  /// and their poses need, and twice a size that ran out. Each slot copies
  /// the whole store, so it is no larger than that. Entities start anew and
  /// every one is written whole.
  void _make() {
    final world = game.runtime.world;
    var names = 1, joints = 0, abs = 0;
    for (final named in game.scenes.liveAgentsByName) {
      if (named.isEmpty) continue;
      names++;
      final n = named.first.nameLower;
      joints += world.pose(n)?.length ?? 0;
      abs += world.pose(n, absolute: true)?.length ?? 0;
    }
    if (!sizeByNeed) names = joints = abs = 0;
    // A size whose need the walk above does not count keeps what it had.
    int room(int now, int need, int least, bool grow, {required bool keep}) {
      var n = (need + (need >> 1) + 255) & ~255;
      if (n < least) n = least;
      if (keep && n < now) n = now;
      if (grow && n < now * 2) n = now * 2;
      return n;
    }

    final keep = !sizeByNeed;
    _capacity = room(
      _capacity,
      names,
      leastCapacity,
      _growCapacity,
      keep: keep,
    );
    _joints = room(_joints, joints, leastJoints, _growJoints, keep: keep);
    _absJoints = room(_absJoints, abs, leastJoints, _growAbs, keep: keep);
    _meshes = room(_meshes, 0, leastMeshes, _growMeshes, keep: true);
    _growCapacity = _growJoints = _growAbs = _growMeshes = _shrink = false;
    close();
    final w = _w = FrameWriter.create(
      simSchema,
      capacity: _capacity,
      pools: {
        'Pose.joints': _joints,
        'Pose.absJoints': _absJoints,
        'LookState.meshList': _meshes,
      },
      slots: 6,
      checked: checked,
    );
    _t = SimTables(w);
    stores++;
    final c = _capacity;
    _agentOf = List.filled(c, null, growable: false);
    _nameOf = List.filled(c, null, growable: false);
    _setOf = List.filled(c, null, growable: false);
    _keyOf = Int32List(c);
    _deep = Int64List(c);
    _seen = Int32List(c);
    _fresh = Uint8List(c);
    _movedAt = Int32List(c);
    _idOfKey = Int32List(game.slice.agentKeyCount)
      ..fillRange(0, game.slice.agentKeyCount, -1);
    _full = true;
    _liveVersion = -1;
    _descriptor = w.describe();
    _despawned.clear();
    _spawned.clear();
    _names.clear();
    _keys.clear();
    // The readers of a new store get every skeleton's joint names again.
    _newSkeletons
      ..clear()
      ..addAll(_allSkeletons());
    _strings.clear();
    _newStrings.clear();
    _firstNew = 1;
  }

  // alloc-cold: a store made again
  Iterable<(int, List<String>)> _allSkeletons() => [
    for (final MapEntry(:key, :value) in _skeletonIds.entries)
      (value, key.names),
  ];

  bool _syncIfChanged(FrameWriter w, SimTables t) {
    if (!_full && game.scenes.liveVersion == _liveVersion) return true;
    return _sync(w, t);
  }

  // alloc-cold: the live agents change at scene adds and removes
  /// Brings the entities in step with the live names. A new name spawns
  /// one, and a name gone despawns its own. Returns false when the store has
  /// no room for a new name or holds four times the live names.
  bool _sync(FrameWriter w, SimTables t) {
    final scenes = game.scenes, slice = game.slice;
    final capacity = w.layout.capacity;
    if (!_full && sizeByNeed && capacity > leastCapacity) {
      var names = 0;
      for (final named in scenes.liveAgentsByName) {
        if (named.isNotEmpty) names++;
      }
      if (names * 4 < capacity) {
        _shrink = true;
        return false;
      }
    }
    _liveVersion = scenes.liveVersion;
    _liveChanged = true;
    final gen = ++_gen;
    if (_idOfKey.length < slice.agentKeyCount) {
      final n = slice.agentKeyCount, had = _idOfKey.length;
      _idOfKey = Int32List(n)
        ..setRange(0, had, _idOfKey)
        ..fillRange(had, n, -1);
    }
    var rank = 0;
    for (final named in scenes.liveAgentsByName) {
      if (named.isEmpty) continue;
      final first = named[0], key = first.data.key;
      final found = named.length > 1 ? scenes.findAgentByKey(key)! : first;
      var id = _idOfKey[key];
      if (id < 0) {
        if (w.live == w.layout.capacity) {
          _growCapacity = true;
          return false;
        }
        id = _spawn(w, t);
        _idOfKey[key] = id;
        _keyOf[id] = key;
        _nameOf[id] = first.nameLower;
        _spawned.add(id);
        _names.add(first.nameLower);
        _keys.add(key);
      }
      _seen[id] = gen;
      t.order.setRank(id, rank++);
      if (!identical(_agentOf[id], found)) {
        _agentOf[id] = found;
        _setOf[id] = game.propsOf(found);
        _fresh[id] = 1;
      }
      t.visibility.setEntry(id, found.data.index);
    }
    for (var id = 1; id < w.highWater; id++) {
      if (!w.isAlive(id) || _seen[id] == gen) continue;
      w.despawn(id);
      _idOfKey[_keyOf[id]] = -1;
      _agentOf[id] = null;
      _nameOf[id] = null;
      _setOf[id] = null;
      _despawned.add(id);
    }
    return true;
  }

  /// A new entity with its components, without a parent or a pose.
  int _spawn(FrameWriter w, SimTables t) {
    final id = w.spawn();
    t.placement
      ..add(id)
      ..setParent(id, -1);
    t.anchor.add(id);
    t.pose
      ..add(id)
      ..setSkeleton(id, -1)
      ..setAbsSkeleton(id, -1);
    t.visibility.add(id);
    t.lookState.add(id);
    t.order.add(id);
    _fresh[id] = 1;
    return id;
  }
}

// alloc-cold: the error of a store that cannot grow
Never _noRoom() => throw StateError(
  'The sim store found no room after growing 40 times. '
  'A pose or a mesh list is larger than any store can hold.',
);
