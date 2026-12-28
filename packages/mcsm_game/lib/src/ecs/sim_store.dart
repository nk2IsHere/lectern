import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import '../input/autopilot.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../sim/part_clock.dart';
import 'pose_easer.dart';
import 'pose_switches.dart';
import 'sim.g.dart';
import 'store_tables.dart';

part 'sim_store_easing.dart';
part 'sim_store_worlds.dart';
part 'sim_store_writes.dart';

/// The sim's frame store. It holds what the build isolate reads of each live
/// agent. Each live agent name has one entity. Entity 0 is the session.
///
/// The slot of a frame is begun when the slot before it is published. While
/// the frame ticks, an agent's moves write its `Anchor` in place. The pose
/// mix writes each placed pose into the slot's `Pose`. The other poses note
/// their entities. [write] then writes the noted poses, marks the mixed rows
/// that changed, writes the rest of the frame and publishes the slot. A pose
/// gets its place at its first write. The frame sends [lastFrame] and
/// [takeTables] with its snapshot. A frame that finds every slot held keeps
/// what it noted, its moves included, for the next frame that finds one.
final class SimStore implements AnchorSink, PoseTarget {
  SimStore(this.game, {this.checked = false}) {
    game.runtime.world
      ..onPose = _poseSet
      ..onLocation = _locationSet
      // The poses that a snapshot set before the store existed. The first
      // frame writes the poses over a skeleton whole, and the others go out
      // with the frame's snapshot as noted.
      ..visitPoses(_poseSet);
    // The slot of a frame begins as its tick starts, after the frame before
    // it went out.
    game
      ..onTickStart = _begin_
      ..onTickEnd = _prepare_;
  }

  final GameSession game;

  /// Makes checked stores, whose slots that no one holds are poisoned.
  final bool checked;

  /// Times the parts of [write].
  PartClock parts = PartClock(on: false);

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
      '$stores stores, $_capacity entities, $_joints joint records, '
      '$mixedPoses poses mixed in place, $copiedPoses copied';

  /// Stores made so far.
  int stores = 0;

  int _capacity = 0, _joints = 0, _meshes = 0;

  /// The least entities and pool records of a store made.
  int leastCapacity = 64, leastJoints = 1024, leastMeshes = 256;

  /// Off, a store is made with the least sizes and doubles the size that
  /// runs out, without room for what the live names need.
  bool sizeByNeed = true;

  /// The sizes that the next store doubles, set by a write that found no
  /// room, and a store made again smaller after the live names fell to a
  /// quarter of its entities.
  bool _growCapacity = false, _growJoints = false;
  bool _growMeshes = false, _shrink = false;

  /// Every entity is written whole in the next frame.
  bool _full = true;

  /// True while the slot of the coming frame is begun. The writes in place
  /// go into it. Without it the moves are noted.
  bool _open = false;

  /// The live agents' version that the entities were last brought in step
  /// with.
  int _liveVersion = -1;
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

  /// The entities whose agent is new this frame, the attached entities, the
  /// entities whose parent changed this frame and those that a chore moved
  /// in this frame and in the frame before.
  final _freshIds = KeptList<int>();
  final _attached = KeptList<int>();
  final _reparented = KeptList<int>();
  var _movedNow = KeptList<int>(), _movedBefore = KeptList<int>();

  /// The lower-cased names whose world pose not over a skeleton changed
  /// since the snapshot before.
  final _otherNoted = KeptList<String>();

  /// The entities whose world pose took another object since the last
  /// write, each once.
  final _posedIds = KeptList<int>();
  var _posed = Uint8List(0);

  /// The entities that moved while no slot was begun, each once.
  final _anchoredIds = KeptList<int>();
  var _anchored = Uint8List(0);

  /// The entities whose runtime attachment was recorded or dropped since
  /// the last write, each once. For each entity the frame of the last change
  /// of its parent.
  final _locatedIds = KeptList<int>();
  var _located = Uint8List(0);
  var _reparentAt = Int32List(0);

  /// A pose's floats while they are written and a view of each length.
  var _flat = Float32List(0);
  final _flatViews = <Float32List?>[];

  /// For each attached entity the count of attachments up its chain and
  /// the joint of its parent that it hangs from, null for the parent's
  /// root. For each entity the frame of the last change of its world. The
  /// attached entities by depth while they are ordered.
  var _depth = Int32List(0);
  final _byDepth = KeptList<int>();
  final _depthStart = Int32List(_deepChain + 2);
  var _boneOf = <String?>[];
  var _worldAt = Int32List(0);

  /// The children of each entity among the attached entities whose world
  /// the store makes from their parent's: those of entity e are
  /// `_childIds[_childStart[e] .. _childStart[e + 1])`. [_childFill] is
  /// scratch for their making.
  var _childStart = Int32List(0), _childIds = Int32List(0);
  var _childFill = Int32List(0);

  /// The parents with a child that hangs from one of their joints, and the
  /// attached entities whose world the world's own walk makes in each frame.
  final _boneParents = KeptList<int>();
  final _walked = KeptList<int>();

  /// The attached entities whose world this frame makes, by depth, and the
  /// frame in which each was queued last.
  final _queued = [for (var d = 0; d <= _deepChain; d++) KeptList<int>()];
  var _queuedAt = Int32List(0);

  /// The string table with ids from 1, and the strings added since the last
  /// [takeTables].
  final _strings = <String, int>{};
  final _newStrings = <String>[];
  int _firstNew = 1;

  /// A world matrix while it is made, the anchor's parts that it is made of
  /// and a parent's world and joint.
  final _world = Matrix4.zero();
  final _parentWorld = Matrix4.zero();
  final _jointScratch = Matrix4.zero();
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

  /// The pose store that the store is the target of, the address of the
  /// pose pool in each slot and its floats.
  ChorePoses? _poses;
  var _poolAddresses = const <int>[];
  int _poolFloats = 0;

  /// For each entity the pose store's entity whose pose has a place in its
  /// `Pose` or -1 for none. For each such pose store entity its entity
  /// here. The list of the entities with a place.
  var _choreOf = Int32List(0);
  var _simOfChore = Int32List(0);
  final _placedIds = KeptList<int>();
  var _listed = Uint8List(0);

  /// Poses that the pose mix changed in place and poses copied here.
  int mixedPoses = 0, copiedPoses = 0;

  /// What eases the poses of a frame, or null when the player has not turned
  /// it on.
  late final _easing = game.slice.smooth ? _Easing(game) : null;

  /// The easer of the frames' poses, null when the option is off. Tests and
  /// tools read it.
  PoseEaser? get easer => _easing?.easer;

  /// The agent of the entity [id].
  String? nameOf(int id) => _nameOf[id];

  @override
  List<int> get poolAddresses => _poolAddresses;

  @override
  int get poolFloats => _poolFloats;

  @override
  int get openSlot => _open ? _w!.slot : -1;

  @override
  int get openFrame => _frame;

  /// The id of each skeleton that a pose of the store met in the session
  /// and the joint names that the store's readers do not have yet.
  final _skeletonIds = Map<SkeletonData, int>.identity();
  final _newSkeletons = <(int, List<String>)>[];

  @override
  void anchorMoved(int entity, Float64List transform) {
    if (!_open) {
      if (_anchored[entity] == 0) {
        _anchored[entity] = 1;
        _anchoredIds.add(entity);
      }
      return;
    }
    final a = _t!.anchor;
    for (var k = 0; k < 7; k++) {
      a.setLocal(entity, k, transform[k]);
    }
  }

  /// Notes the entity of a world pose that [AgentWorld.onPose] gives. Its
  /// joints are written at [write], from the pose as the frame ends. The
  /// render step's late mix of a held skeleton refills the lists of the
  /// pose that the poses pass recorded, which stays the same object.
  void _poseSet(String key, Map<String, JointValue>? pose) {
    if (pose is PoseView && _open && _mixedInPlace(key, pose)) return;
    if (pose != null && poseSkeleton(pose) == null) _otherNoted.add(key);
    final id = _idOfName(key);
    if (id <= 0 || _posed[id] != 0) return;
    _posed[id] = 1;
    _posedIds.add(id);
  }

  /// Notes the entity of an agent whose runtime attachment changed. Its
  /// parent is read again at [write].
  void _locationSet(String key) {
    final id = _idOfName(key);
    if (id <= 0 || _located[id] != 0) return;
    _located[id] = 1;
    _locatedIds.add(id);
  }

  /// The lower-cased names whose world pose not over a skeleton changed
  /// since the last call. The caller reads them and clears the list.
  KeptList<String> get otherPoses => _otherNoted;

  /// Writes the rest of the frame into its slot, publishes it and begins the
  /// slot of the next frame. A frame that finds every slot held writes
  /// nothing. The next frame then writes every entity.
  void write() {
    _extracted = true;
    if (_preparedAt == game.frame) {
      _preparedAt = -1;
      return;
    }
    _preparedAt = -1;
    for (var attempt = 0; ; attempt++) {
      if (_w == null || _growing) _make();
      final w = _w!, t = _t!;
      if (!_open) {
        if (!w.begin(++_frame)) {
          skipped++;
          lastFrame = 0;
          return;
        }
        _open = true;
      }
      if (w.highWater == 0) t.camera.add(w.spawn());
      parts.lap('x.begun');
      final ok = _syncIfChanged(w, t) && _writeFrame(w, t);
      w.publish();
      parts.lap('x.publish');
      _open = false;
      if (ok) {
        _published();
        return;
      }
      if (attempt == 40) _noRoom();
    }
  }

  /// The bookkeeping of a frame that its slot holds whole.
  void _published() {
    written++;
    lastFrame = _frame;
    _full = false;
    _liveChanged = false;
    for (var i = 0; i < _freshIds.length; i++) {
      _fresh[_freshIds[i]] = 0;
    }
    _freshIds.clear();
    _clearNoted();
  }

  /// True after a frame went out, which the frame after it likely does too.
  bool _extracted = false;

  /// The game frame whose tick end wrote the open slot, -1 for none.
  int _preparedAt = -1;

  /// The times of the parts of the tick end's write, which the next [write]
  /// gives with its own.
  final tickParts = <(String, double)>[];
  late final _tickClock = PartClock(on: parts.on);

  late final _prepare_ = _prepare;

  /// Writes the frame into the open slot and publishes it as the tick ends,
  /// when the frame before it went out. The frame's [write] then has nothing
  /// left to do. A frame that found no slot, a new store and a frame without
  /// room in a pool are left to [write].
  void _prepare() {
    if (!_extracted) return;
    _extracted = false;
    final w = _w, t = _t;
    if (w == null || t == null || !_open || _growing || w.highWater == 0) {
      return;
    }
    final clock = parts;
    parts = _tickClock..start(tickParts);
    final ok = _syncIfChanged(w, t) && _writeFrame(w, t);
    // A frame without room publishes its slot too, as [write] does, and
    // [write] makes the store again.
    w.publish();
    parts
      ..lap('x.publish')
      ..stop();
    parts = clock;
    _open = false;
    if (ok) {
      _published();
      _preparedAt = game.frame;
    }
  }

  late final _begin_ = _begin;

  /// Begins the slot of the frame that ticks now, unless one is open or the
  /// store is to be made again. A frame that finds every slot held notes
  /// its writes for the next slot.
  void _begin() {
    final w = _w;
    if (w == null || _open || _growing) return;
    _open = w.begin(++_frame);
  }

  bool get _growing => _growCapacity || _growJoints || _growMeshes || _shrink;

  void _clearNoted() {
    for (var i = 0; i < _posedIds.length; i++) {
      _posed[_posedIds[i]] = 0;
    }
    _posedIds.clear();
    for (var i = 0; i < _anchoredIds.length; i++) {
      _anchored[_anchoredIds[i]] = 0;
    }
    _anchoredIds.clear();
    for (var i = 0; i < _locatedIds.length; i++) {
      _located[_locatedIds[i]] = 0;
    }
    _locatedIds.clear();
  }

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
    if (identical(game.onTickStart, _begin_)) game.onTickStart = null;
    if (identical(game.onTickEnd, _prepare_)) game.onTickEnd = null;
    if (identical(_poses?.target, this)) _poses!.setTarget(null);
    _poses = null;
    _closeWriter();
  }

  void _closeWriter() {
    final w = _w;
    _w = null;
    _t = null;
    _open = false;
    for (var id = 0; id < _agentOf.length; id++) {
      _agentOf[id]?.storeEntity = 0;
    }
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
    var names = 1, joints = 0;
    for (final named in game.scenes.liveAgentsByName) {
      if (named.isEmpty) continue;
      names++;
      joints += world.pose(named.first.nameLower)?.length ?? 0;
    }
    if (!sizeByNeed) names = joints = 0;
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
    _meshes = room(_meshes, 0, leastMeshes, _growMeshes, keep: true);
    _growCapacity = _growJoints = _growMeshes = _shrink = false;
    _closeWriter();
    final w = _w = FrameWriter.create(
      simSchema,
      capacity: _capacity,
      pools: {'Pose.joints': _joints, 'LookState.meshList': _meshes},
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
    _posed = Uint8List(c);
    _posedIds.clear();
    _anchored = Uint8List(c);
    _anchoredIds.clear();
    _located = Uint8List(c);
    _locatedIds.clear();
    _reparentAt = Int32List(c);
    _depth = Int32List(c);
    _choreOf = Int32List(c)..fillRange(0, c, -1);
    _simOfChore = Int32List(0);
    _placedIds.clear();
    _listed = Uint8List(c);
    _boneOf = List.filled(c, null, growable: false);
    _worldAt = Int32List(c);
    _childStart = Int32List(c + 1);
    _childIds = Int32List(c);
    _childFill = Int32List(c + 1);
    _boneParents.clear();
    _walked.clear();
    _queuedAt = Int32List(c);
    _freshIds.clear();
    _attached.clear();
    _reparented.clear();
    _movedNow.clear();
    _movedBefore.clear();
    _idOfKey = Int32List(game.slice.agentKeyCount)
      ..fillRange(0, game.slice.agentKeyCount, -1);
    _full = true;
    _liveVersion = -1;
    _descriptor = w.describe();
    final poolAt = w.layout.poolData[_jointsPool];
    _poolAddresses = [for (final a in _descriptor!.addresses) a + poolAt];
    _poolFloats = w.layout.poolElements[_jointsPool];
    (_poses = game.runtime.engine.poses).setTarget(this);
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
        _agentOf[id]?.storeEntity = 0;
        _agentOf[id] = found;
        found
          ..storeEntity = id
          ..anchorSink = this;
        _setOf[id] = game.propsOf(found);
        _markFresh(id);
      }
      t.visibility.setEntry(id, found.data.index);
    }
    for (var id = 1; id < w.highWater; id++) {
      if (!w.isAlive(id) || _seen[id] == gen) continue;
      w.despawn(id);
      _unplace(id);
      _idOfKey[_keyOf[id]] = -1;
      _agentOf[id]?.storeEntity = 0;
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
      ..setSkeleton(id, -1);
    t.visibility.add(id);
    t.lookState.add(id);
    t.order.add(id);
    t.attachment.add(id);
    _markFresh(id);
    return id;
  }

  void _markFresh(int id) {
    if (_fresh[id] != 0) return;
    _fresh[id] = 1;
    _freshIds.add(id);
  }
}

// alloc-cold: the error of a store that cannot grow
Never _noRoom() => throw StateError(
  'The sim store found no room after growing 40 times. '
  'A pose or a mesh list is larger than any store can hold.',
);
