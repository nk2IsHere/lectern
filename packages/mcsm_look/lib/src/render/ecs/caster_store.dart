import 'dart:async' show unawaited;
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'build.g.dart';
import 'reach_lights.dart';

export 'build.g.dart' show BuildTables;
export 'reach_lights.dart' show reachSlots;

/// The worker isolates of the player's build store pools, from
/// `MCSM_BUILD_WORKERS`. The default is 0, which starts none and runs the
/// reach on the build isolate.
final buildWorkers = _workersSet ?? 0;

final _workersSet = int.tryParse(
  Platform.environment['MCSM_BUILD_WORKERS'] ?? '',
);

/// The env-shadow casters of a drawn view and the frame's local lights in a
/// build store, with the system that finds the lights that each caster
/// reaches ([ReachLights]). A frame begins with [beginFrame], writes the
/// casters that changed and the lights, runs [run] and then reads the bits.
/// The frame's slot stays bound until the next [beginFrame].
final class CasterStore {
  // alloc-cold: a store is made once per builder memory
  CasterStore({this.capacity = 4096}) {
    _open();
  }

  /// The entities that the store holds. A store that runs out is made again
  /// at twice the size. Every caster is then written again.
  int capacity;

  /// The worker isolates of each store made from now on, 0 for none, which
  /// is the default unless `MCSM_BUILD_WORKERS` is set. The store's isolate
  /// runs the systems alone until its pool has started, with the same bytes.
  static int workers = _workersSet ?? 0;

  /// Runs on each worker's thread as it leaves its event loop, such as a raise
  /// of the thread's priority. A top-level or static function.
  static void Function()? onWorkerThread;

  late FrameWriter _w;
  late BuildTables t;
  late ReachLights _reach;
  late Schedule _schedule;
  WorkerPool? _pool;

  /// The start of the pool of the current store, null once it has ended.
  Future<void>? _starting;

  /// Moves with each store made. An entity holds within the store it was
  /// spawned in.
  int stores = 0;

  int _frame = 0;
  bool _writing = false;

  /// The frame of the bound slot.
  int get frame => _frame;

  // alloc-cold: a store is made once per builder memory and when it runs out
  void _open() {
    _w = FrameWriter.create(buildSchema, capacity: capacity);
    t = BuildTables(_w);
    _reach = ReachLights(t);
    _schedule = Schedule(_w, [_reach]);
    _frame = _ran = 0;
    _writing = false;
    stores++;
    _slotOf.clear();
    _slotNames.fillRange(0, _slotNames.length, null);
    _count = 0;
    if (workers > 0) _spawnPool(_w);
  }

  // alloc-cold: a pool starts once per store
  void _spawnPool(FrameWriter w) {
    late final Future<void> s;
    s = _starting =
        WorkerPool.spawn(
              w,
              workers: workers,
              setup: buildSystems,
              onThread: onWorkerThread,
            )
            .then((pool) async {
              if (!identical(w, _w)) {
                await pool.close();
                return;
              }
              _pool = pool;
              _schedule = Schedule(w, [pool.systems[0]], pool: pool);
              _reach = pool.systems[0] as ReachLights;
            })
            .whenComplete(() {
              if (identical(_starting, s)) _starting = null;
            });
    unawaited(s);
  }

  /// Ends the open frame and starts the next.
  void beginFrame() {
    if (_writing) _w.publish();
    _w.begin(++_frame);
    _writing = true;
    _dirty.fillRange(0, _dirty.length, 0);
  }

  /// Whether the last spawn found no room. The caller then writes every
  /// caster again into a new store ([grow]).
  bool full = false;

  /// Returns a new caster entity, or -1 when the store is full.
  int spawn() {
    if (_w.highWater == _w.layout.capacity && _w.live == _w.highWater) {
      full = true;
      return -1;
    }
    final id = _w.spawn();
    t
      ..caster.add(id)
      ..reach.add(id);
    return id;
  }

  void despawn(int id) => _w.despawn(id);

  // alloc-cold: a store that ran out
  /// Makes the store again at twice its capacity, with no casters and no
  /// lights and begins its first frame.
  void grow() {
    final old = _w, pool = _pool, start = _starting;
    _pool = null;
    _starting = null;
    if (_writing) old.publish();
    capacity *= 2;
    full = false;
    _open();
    // The old store is freed after its pool's start has ended. That start
    // closes the pool that it made for the old store.
    unawaited(() async {
      await _settled(start);
      await pool?.close();
      await old.close();
    }());
    beginFrame();
  }

  /// Waits for [f] to end, without its error.
  static Future<void> _settled(Future<void>? f) async {
    if (f == null) return;
    try {
      await f;
    } on Object {
      return;
    }
  }

  /// Writes caster [id]'s sphere and light groups [groups].
  void setCaster(int id, double x, double y, double z, double r, int groups) {
    t.caster
      ..setSphere(id, 0, x)
      ..setSphere(id, 1, y)
      ..setSphere(id, 2, z)
      ..setSphere(id, 3, r)
      ..setGroups(id, 0, groups & 0xFFFFFFFF)
      ..setGroups(id, 1, (groups >> 32) & 0xFFFFFFFF);
  }

  /// Whether caster [id]'s light groups are [groups].
  bool sameGroups(int id, int groups) =>
      t.caster.groups(id, 0) == groups & 0xFFFFFFFF &&
      t.caster.groups(id, 1) == (groups >> 32) & 0xFFFFFFFF;

  /// The slot of each light by its name, the light of each slot and the
  /// frame that last gave the slot a light.
  final _slotOf = <String, int>{};
  // alloc: once per store owner
  final _slotNames = List<String?>.filled(reachSlots, null);
  // alloc: once per store owner
  final _slotFrames = Int32List(reachSlots);
  int _count = 0, _ran = 0;

  /// The slots whose light changed in this frame, a bit per slot.
  // alloc: once per store owner
  final _dirty = Uint32List(reachSlots >> 5);

  /// The slot of the light [name] in this frame, -1 for a light past the
  /// slots or not given ([setLight]).
  int slotOf(String name) {
    final s = _slotOf[name];
    return s != null && _slotFrames[s] == _frame ? s : -1;
  }

  /// Gives the light [name] a slot in this frame with its position [x], [y],
  /// [z], [radius] and light groups [groups]. Returns its slot, or -1 when
  /// every slot is taken.
  int setLight(
    String name,
    double x,
    double y,
    double z,
    double radius,
    int groups,
  ) {
    var s = _slotOf[name] ?? -1;
    if (s < 0 || _slotFrames[s] < _frame - 1) s = _freeSlot(name);
    if (s < 0) return -1;
    _slotFrames[s] = _frame;
    final l = t.lights;
    final lo = groups & 0xFFFFFFFF, hi = (groups >> 32) & 0xFFFFFFFF;
    if (s >= _count ||
        !_sameDouble(l.spheres(4 * s), x) ||
        !_sameDouble(l.spheres(4 * s + 1), y) ||
        !_sameDouble(l.spheres(4 * s + 2), z) ||
        !_sameDouble(l.spheres(4 * s + 3), radius) ||
        l.groups(2 * s) != lo ||
        l.groups(2 * s + 1) != hi) {
      _dirty[s >> 5] |= 1 << (s & 31);
    }
    l
      ..setSpheres(4 * s, x)
      ..setSpheres(4 * s + 1, y)
      ..setSpheres(4 * s + 2, z)
      ..setSpheres(4 * s + 3, radius)
      ..setGroups(2 * s, lo)
      ..setGroups(2 * s + 1, hi);
    if (s >= _count) l.count = _count = s + 1;
    return s;
  }

  /// The same double, bit for bit.
  static bool _sameDouble(double a, double b) =>
      a == b && a.isNegative == b.isNegative || a.isNaN && b.isNaN;

  /// A slot that no light took in the frame before, given to [name].
  int _freeSlot(String name) {
    for (var s = 0; s < reachSlots; s++) {
      if (_slotNames[s] != null && _slotFrames[s] >= _frame - 1) continue;
      if (_slotNames[s] case final old?) _slotOf.remove(old);
      _slotNames[s] = name;
      _slotOf[name] = s;
      return s;
    }
    return -1;
  }

  /// Runs the reach over the casters that changed, and over every caster for
  /// the lights that changed in this frame.
  void run() {
    final l = t.lights..since = _ran;
    var dirty = 0;
    for (var w = 0; w < _dirty.length; w++) {
      l.setDirty(w, _dirty[w]);
      dirty |= _dirty[w];
    }
    if (dirty != 0) _reach.lastRun = 0;
    _schedule.run();
    _ran = _frame;
  }

  /// Whether caster [id] reaches the light of [slot].
  bool reaches(int id, int slot) =>
      (t.reach.lights(id, slot >> 5) >> (slot & 31)) & 1 != 0;

  /// Whether the reach of caster [id] to the light of [slot] changed in this
  /// frame. The flips hold for a caster that changed in this frame and for a
  /// light that did.
  bool flipped(int id, int slot) =>
      (t.caster.version(id) == _frame ||
          (_dirty[slot >> 5] >> (slot & 31)) & 1 != 0) &&
      (t.reach.flips(id, slot >> 5) >> (slot & 31)) & 1 != 0;

  /// Caster [id]'s sphere coordinate [k] and its light groups.
  double sphere(int id, int k) => t.caster.sphere(id, k);
  int groups(int id) => t.caster.groups(id, 0) | t.caster.groups(id, 1) << 32;

  /// The stages that ran on the pool's workers so far, 0 without a pool.
  int get workerStages => _pool?.stages ?? 0;
}
