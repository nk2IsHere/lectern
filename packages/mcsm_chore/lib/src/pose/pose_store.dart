import 'dart:async';
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart' show JointValue;
import '../slice/slice_index.dart' show SkeletonData;
import 'clock_system.dart';
import 'pose_assets.dart';
import 'pose_ops.dart';
import 'pose_system.dart';
import 'pose_target.dart';
import 'pose_view.dart';
import 'pose_writer.dart';
import 'poses.g.dart';
import 'root_system.dart';
import 'routing_system.dart';
import 'value_ops.dart';
import 'value_sweep.dart';
import 'value_system.dart';

/// The pools of the schema, in its order.
const _opsPool = 0, _valuesPool = 1, _localPool = 2, _absolutePool = 3;
const _worldPool = 4, _hintsPool = 5, _valueOpsPool = 6, _valueValsPool = 7;
const _valueOutPool = 8;

/// The chore engine's store of poses and binding clocks. It holds a store
/// that only its isolate writes, its asset tables and the schedules of
/// [PoseMix], [ClockStep] and [ValueMixSystem], which run on a pool of
/// worker isolates once [startWorkers] has one ready. Each posed agent, each
/// agent that the values pass drives, each bound resource binding and each
/// bound root chore has one entity.
///
/// A frame's slot stays bound from [beginFrame] to the next one. Every
/// reader of a pose on this isolate reads that slot. The control writes each agent's
/// records into its [PoseOps], [commit] copies them into the agent's
/// `Binding` and [run] mixes the agents of one run.
final class ChorePoses {
  // alloc-cold: once per engine
  ChorePoses() : assets = PoseAssets() {
    _memory.assets = assets;
    _finalizer.attach(this, _memory, detach: this);
    _make(_capacity, _records);
    _views = assets.views();
    _gen = assets.generation;
    _local = PoseMix(tables, _views);
    _serial = Schedule(_w, [_local]);
    _clocks();
  }

  /// The store that the mix also writes the placed poses into, null for
  /// none, its views on this isolate and the count of its changes.
  PoseTarget? get target => _target;
  PoseTarget? _target;
  PoseTargetViews? _targetViews;
  int _targetGen = 0;

  /// The routing step on this isolate, its schedules here and on the pool
  /// and the query of the bindings whose routing changed in the frame.
  late RoutingStep _routing;
  late Schedule _routingSerial;
  Schedule? _routingPooled;
  late Query _routed;

  /// The step of the root chores' controllers and its schedule, on this
  /// isolate.
  late RootStep _rootStep;
  late Schedule _rootSerial;

  /// The value mix on this isolate, its schedule and its schedule on the
  /// pool.
  late ValueMixSystem _values;
  late Schedule _valuesSerial;
  Schedule? _valuesPooled;

  final PoseAssets assets;
  late PoseAssetViews _views;
  int _gen = 0;

  late FrameWriter _w;
  late PosesTables tables;
  late PoseMix _local;
  late Schedule _serial;
  WorkerPool? _pool;
  Schedule? _pooled;

  /// The clock steps of even and odd depth on this isolate and their
  /// schedules on the pool.
  late ClockStep _evenStep, _oddStep;
  late Schedule _evenSerial, _oddSerial;

  Schedule? _evenPooled, _oddPooled;

  /// The workers that [startWorkers] asked for.
  int workers = 0;

  /// The start of a pool that is not ready yet, null without one.
  Future<void>? starting;

  /// The sizes of the first store, which a scene of many agents doubles.
  int _capacity = 128;
  final _records = <String, int>{
    'Binding.ops': 8192,
    'Binding.values': 1024,
    'PoseLocal.joints': 8192,
    'PoseAbsolute.joints': 16384,
    'PoseWorld.joints': 16384,
    'PoseHints.hints': 65536,
    'ValueMix.ops': 16384,
    'ValueMix.vals': 1024,
    'ValueOut.out': 4096,
  };

  /// The native memory of the store, its pool and its tables, which the
  /// finalizer frees when the store is let go without [close].
  final _memory = _PoseMemory();
  static final _finalizer = Finalizer<_PoseMemory>((m) => m.free());

  int _frame = 0, _runs = 0, _clockRuns = 0;
  bool _closed = false;

  /// Runs so far, on the workers and on this isolate.
  int pooledRuns = 0, serialRuns = 0;

  /// Stores made so far.
  int stores = 0;

  final _ops = <PoseOps?>[];

  /// The counts as a log line.
  String get census =>
      'pose store: $workers workers, $pooledRuns runs on them, $serialRuns '
      'on the sim isolate, $stores stores, ${assets.generation} remade '
      'asset tables';

  /// The pose store's frame, which moves at each [beginFrame].
  int get frame => _frame;

  // alloc-cold: a store and its tables
  void _make(int capacity, Map<String, int> records) {
    _w = FrameWriter.create(
      posesSchema,
      capacity: capacity,
      pools: records,
      slots: 2,
    );
    tables = PosesTables(_w);
    _memory.writer = _w;
    stores++;
    // A store made again keeps the frame, which keeps the records that the
    // agents wrote in it.
    if (_frame == 0) _frame = 1;
    _w.begin(_frame);
  }

  /// Publishes the last frame's slot and begins the next one.
  void beginFrame() {
    if (assets.generation != _gen) _newAssets();
    _w.publish();
    _frame++;
    _w.begin(_frame);
    final late = _late;
    for (var i = 0; i < late.length; i++) {
      _w.despawn(late[i]);
    }
    late.clear();
  }

  /// The entities that [despawnClock] lets go at the next [beginFrame].
  // alloc: once per store
  final _late = KeptList<int>();

  /// A new run number, not 0.
  int newRun() {
    _runs = (_runs + 1) & 0x7FFFFFFF;
    if (_runs == 0) _runs = 1;
    return _runs;
  }

  final _slots = Expando<PoseSlots>('pose slots');

  /// The slots of [sk] and its row in the asset tables.
  PoseSlots slotsOf(SkeletonData sk) =>
      _slots[sk] ??= PoseSlots(sk, assets.skeleton(sk));

  // alloc-cold: a store and its tables
  void _clocks() {
    _evenStep = ClockStep(tables, _views, odd: false);
    _oddStep = ClockStep(tables, _views, odd: true);
    _evenSerial = Schedule(_w, [_evenStep]);
    _oddSerial = Schedule(_w, [_oddStep]);
    _values = ValueMixSystem(tables, _views);
    _valuesSerial = Schedule(_w, [_values]);
    _rootStep = RootStep(tables);
    _rootSerial = Schedule(_w, [_rootStep]);
    _routing = RoutingStep(tables);
    _routingSerial = Schedule(_w, [_routing]);
    final t = tables;
    _routed = Query(_w, all: [t.routing], changed: t.routing);
  }

  /// Sets every binding's contribution and routing bits from the clocks as
  /// they are now, on the workers when a pool is ready and the depths hold
  /// [parallelClocks] bindings or more.
  void runRouting(int bindings) {
    final pooled = _routingPooled;
    if (pooled != null && bindings >= parallelClocks) {
      pooled.run();
      pooledRuns++;
    } else {
      _routingSerial.run();
      serialRuns++;
    }
  }

  /// The first clock entity whose routing bits changed in this frame, -1 for
  /// none. [nextRouted] gives the others.
  int firstRouted() => _routed.first(since: _w.prevFrame);
  int nextRouted() => _routed.next();

  /// A new entity that holds a root chore's time and its controller.
  int spawnRoot() {
    final id = spawnChore();
    tables.rootClock.add(id);
    return id;
  }

  /// Steps every bound root chore's controller by [dt], in float with
  /// [float], into its row's next fields.
  void runRoots(double dt, bool float) {
    tables.rootRun
      ..dt = dt
      ..float = float ? 1 : 0;
    _rootSerial.run();
    serialRuns++;
  }

  /// Takes the step of root [id] into its state unless the step needs Dart.
  /// Returns whether it took it.
  bool takeRoot(int id) {
    final c = tables.rootClock;
    if (c.events(id) != 0) return false;
    c
      ..setTime(id, c.next(id, nextTime))
      ..setOwn(id, c.next(id, nextOwn))
      ..setFade(id, fadeTime, c.next(id, nextFadeTime))
      ..setFlags(id, c.nextFlags(id));
    return true;
  }

  /// A new entity of an agent's values.
  int spawnValues() {
    _room();
    final id = _w.spawn();
    tables.valueMix.add(id);
    tables.valueOut.add(id);
    return id;
  }

  /// Copies the value records [o] of entity [id] into its `ValueMix`, gives
  /// it [run] and room for its outputs.
  void commitValues(int id, ValueOps o, int run) {
    _valueRows++;
    _fit(_valueOpsPool, id, o.count);
    _fit(_valueValsPool, id, o.joints);
    _fit(_valueOutPool, id, o.outputs);
    final t = tables, v = t.valueMix;
    v
      ..setRun(id, run)
      ..setLayers(id, o.layers)
      ..resizeOps(id, o.count)
      ..resizeVals(id, o.joints);
    if (t.valueOut.outLength(id) < o.outputs) {
      t.valueOut.resizeOut(id, o.outputs);
    }
    final k = _w.chunkOf(id), r = _w.rowOf(id);
    v.view(k);
    _copy(
      v,
      r,
      v.opsData,
      v.opsOffsetAt(r),
      o.ops,
      o.count * valueWords,
      8,
      _w.layout.poolData[_valueOpsPool],
    );
    _copy(
      v,
      r,
      v.valsData,
      v.valsOffsetAt(r),
      o.vals,
      o.joints * 8,
      4,
      _w.layout.poolData[_valueValsPool],
    );
  }

  int _valueRows = 0;

  /// The least agents of a run that mixes its values on the workers. A run
  /// of fewer takes less time on this isolate than the workers' wake.
  int parallelValueRows = 64;

  /// With a sweep, each run with a pool ready mixes on this isolate and on
  /// the workers, and the sweep notes both times.
  ValueSweep? valueSweep;

  /// Mixes the values of the agents whose run is [run], on the workers when a
  /// pool is ready and the run has [parallelValueRows] agents or more.
  void runValues(int run) {
    if (assets.generation != _gen) _newAssets();
    tables.valueRun.run = run;
    final pooled = _valuesPooled, rows = _valueRows;
    _valueRows = 0;
    final sweep = valueSweep;
    if (sweep != null && pooled != null) {
      sweep.time(rows, _valuesSerial, pooled);
      return;
    }
    if (pooled != null && rows >= parallelValueRows) {
      pooled.run();
      pooledRuns++;
    } else {
      _valuesSerial.run();
      serialRuns++;
    }
  }

  /// A new entity that holds a root chore's time.
  int spawnChore() {
    _room();
    final id = _w.spawn();
    tables.choreTimeA.add(id);
    return id;
  }

  /// A new entity of a resource binding's clock, of a voice, sound or
  /// snapshot resource with [sound].
  int spawnClock({bool sound = false}) {
    _room();
    final id = _w.spawn();
    final t = tables;
    if (sound) t.soundClock.add(id);
    t.clock.add(id);
    t.routing.add(id);
    t.weight.add(id);
    t.choreTimeA.add(id);
    t.choreTimeB.add(id);
    return id;
  }

  /// Lets an entity of [spawnChore] or [spawnClock] go.
  ///
  /// The entity stays until the next [beginFrame]. The pose records of the
  /// frame name the clocks of their bindings, and the render step's mix of a
  /// held skeleton runs them again after Lua's steps of the frame, which may
  /// stop the chore.
  void despawnClock(int id) => _late.add(id);

  /// A new run of the clock steps, not 0.
  int newClockRun() {
    _clockRuns = (_clockRuns + 1) & 0x7FFFFFFF;
    if (_clockRuns == 0) _clockRuns = 1;
    return _clockRuns;
  }

  /// Sets the clock of entity [id] from its chore's time [choreTime] with
  /// the clock step's kernel, on this isolate.
  void stepClockRow(int id, double choreTime) {
    if (assets.generation != _gen) _newAssets();
    final c = tables.clock..view(_w.chunkOf(id));
    stepClock(c, _views, _w.rowOf(id), choreTime);
  }

  /// The least bindings of a depth that step on the workers.
  int parallelClocks = 256;

  /// Steps the bindings of [depth] whose chore's time is of [run], on the
  /// workers when a pool is ready and the depth has [parallelClocks]
  /// bindings or more.
  void runClocks(int run, int depth, int bindings) {
    if (assets.generation != _gen) _newAssets();
    tables.clockRun
      ..run = run
      ..depth = depth;
    final odd = depth & 1 != 0;
    final pooled = odd ? _oddPooled : _evenPooled;
    if (pooled != null && bindings >= parallelClocks) {
      pooled.run();
      pooledRuns++;
    } else {
      (odd ? _oddSerial : _evenSerial).run();
      serialRuns++;
    }
  }

  void _room() {
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(capacity: _capacity * 2);
    }
  }

  /// Gives [e] an entity of this store with every component of a posed
  /// agent when it has none.
  void place(PoseEntity e) {
    if (e.id >= 0 && identical(e.store, this)) return;
    e
      ..store = this
      ..id = spawn()
      ..slots = null;
  }

  /// A new entity with every component of a posed agent.
  int spawn() {
    _room();
    final id = _w.spawn();
    final t = tables;
    t.binding.add(id);
    t.binding.setSkeleton(id, -1);
    t.poseLocal.add(id);
    t.poseAbsolute.add(id);
    t.poseWorld.add(id);
    t.poseHints.add(id);
    t.poseOut
      ..add(id)
      ..setAt(id, -1);
    while (_ops.length <= id) {
      // alloc: a higher entity than any before
      _ops.add(null);
    }
    return id;
  }

  void despawn(int id) {
    _w.despawn(id);
    _ops[id]?.reset(-1);
  }

  /// Sets the store that the mix also writes the placed poses into, null
  /// for none. Every place is dropped. The pool starts again over the new
  /// target and the runs mix on this isolate until it is ready.
  // alloc-cold: a target's store made or ended
  void setTarget(PoseTarget? target) {
    if (_closed) return;
    _target = target;
    _targetGen++;
    _targetViews = PoseTargetViews.attach(PoseTargetViews.describe(target));
    _local.target = _targetViews;
    final o = tables.poseOut;
    for (var id = 0; id < _w.highWater; id++) {
      if (_w.isAlive(id) && o.has(id)) o.setAt(id, -1);
    }
    if (workers > 0) unawaited(_restart());
  }

  /// Gives the pose of [id] a place in the target's pool from float [at],
  /// with room for [slots] name slots of the skeleton row [skeleton]. -1
  /// drops the place.
  void placeOut(int id, int at, int slots, int skeleton) {
    final o = tables.poseOut;
    if (!o.has(id)) return;
    o
      ..setAt(id, at)
      ..setSlots(id, slots)
      ..setSkeleton(id, skeleton);
  }

  /// True when the mix wrote range [range] of [id]'s pose in its place in
  /// the target's slot of [frame], with room for [slots] name slots of
  /// [skeleton].
  bool wroteOut(int id, int frame, int range, int slots, int skeleton) {
    final o = tables.poseOut;
    return id >= 0 &&
        id < _w.highWater &&
        _w.isAlive(id) &&
        o.has(id) &&
        o.at(id) >= 0 &&
        o.wrote(id) == frame &&
        o.range(id) == range &&
        o.slots(id) == slots &&
        o.skeleton(id) == skeleton;
  }

  /// True when the mix changed a bit of [id]'s pose in its place in the
  /// target's slot of [frame].
  bool movedOut(int id, int frame) {
    final o = tables.poseOut;
    return id >= 0 &&
        id < _w.highWater &&
        _w.isAlive(id) &&
        o.has(id) &&
        o.at(id) >= 0 &&
        o.moved(id) == frame;
  }

  /// The records of [id] for this frame, emptied at their first ask in it.
  PoseOps opsOf(int id) {
    final o = opsPeek(id);
    if (o.frame != _frame) o.reset(_frame);
    return o;
  }

  /// The records of [id] as they are, of this frame or an earlier one.
  PoseOps opsPeek(int id) =>
      // alloc: an entity's first records
      _ops[id] ??= PoseOps(assets);

  /// Gives [id] the name slots of [slots] with the held value of each from
  /// [held] or none. Gives it two ranges of the pose and two of the absolute
  /// pose. Both ranges keep their values where the count of slots stays.
  // alloc-cold: a skeleton bound to an agent
  void bind(int id, PoseSlots slots, JointValue? Function(String name) held) {
    final n = slots.length;
    _fit(_localPool, id, n);
    _fit(_absolutePool, id, 2 * n);
    _fit(_worldPool, id, 2 * n);
    final t = tables;
    t.binding.setSkeleton(id, slots.row);
    t.poseLocal.resizeJoints(id, n);
    t.poseAbsolute.resizeJoints(id, 2 * n);
    t.poseWorld.resizeJoints(id, 2 * n);
    for (var s = 0; s < n; s++) {
      final v = held(slots.names[s]);
      for (var k = 0; k < 8; k++) {
        t.poseLocal.setJoints(id, s, k, _held(v, k));
      }
    }
  }

  /// Writes a snapshot's [local] values of each slot of [id] and both
  /// ranges of its [absolute] pose and [world] pose.
  // alloc-cold: a snapshot
  void restore(
    int id,
    PoseSlots slots,
    List<double> local,
    List<double> absolute,
    List<double> world,
  ) {
    bind(id, slots, (_) => null);
    final t = tables;
    for (var i = 0; i < local.length; i++) {
      t.poseLocal.setJoints(id, i >> 3, i & 7, local[i]);
    }
    for (var i = 0; i < absolute.length; i++) {
      t.poseAbsolute.setJoints(id, i ~/ 7, i % 7, absolute[i]);
    }
    for (var i = 0; i < world.length; i++) {
      t.poseWorld.setJoints(id, i ~/ 7, i % 7, world[i]);
    }
  }

  static double _held(JointValue? v, int k) => v == null
      ? 0
      : k < 4
      ? v.rotation.storage[k]
      : k < 7
      ? v.translation.storage[k - 4]
      : 1;

  /// The held value of name slot [s] of [id], null when never written.
  // alloc-cold: a skeleton bound to an agent, a snapshot
  JointValue? heldValue(int id, int s) {
    final p = tables.poseLocal;
    if (p.joints(id, s, 7) == 0) return null;
    return JointValue(
      Quaternion(
        p.joints(id, s, 0),
        p.joints(id, s, 1),
        p.joints(id, s, 2),
        p.joints(id, s, 3),
      ),
      Vector3(p.joints(id, s, 4), p.joints(id, s, 5), p.joints(id, s, 6)),
    );
  }

  /// Copies the records of [id] into its `Binding` and gives it [run].
  void commit(int id, int run) {
    final o = opsOf(id);
    _runOps += o.count;
    _fit(_opsPool, id, o.count);
    _fit(_valuesPool, id, o.valueCount);
    _fit(_hintsPool, id, o.hints);
    // The tables after the fits, which may have made the store again.
    final t = tables, b = t.binding;
    b
      ..setRun(id, run)
      ..resizeOps(id, o.count)
      ..resizeValues(id, o.valueCount);
    if (t.poseHints.hintsLength(id) != o.hints) {
      t.poseHints.resizeHints(id, o.hints);
    }
    final k = _w.chunkOf(id), r = _w.rowOf(id);
    b.view(k);
    _copy(
      b,
      r,
      b.opsData,
      b.opsOffsetAt(r),
      o.ops,
      o.count * opWords,
      8,
      _w.layout.poolData[_opsPool],
    );
    _copy(
      b,
      r,
      b.valuesData,
      b.valuesOffsetAt(r),
      o.values,
      o.valueCount * 8,
      4,
      _w.layout.poolData[_valuesPool],
    );
  }

  /// Copies [n] elements of [bytes] bytes each from [src] into [data] at
  /// [at] and marks the row and each page that they cover.
  static void _copy(
    Table b,
    int r,
    List<double> data,
    int at,
    List<double> src,
    int n,
    int bytes,
    int poolAt,
  ) {
    if (n == 0) return;
    data.setRange(at, at + n, src);
    final first = poolAt + at * bytes, last = poolAt + (at + n) * bytes - 1;
    for (var p = first >> chunkShift; p <= last >> chunkShift; p++) {
      b.poolChangedRow(r, p == first >> chunkShift ? first : p << chunkShift);
    }
  }

  /// The least records of a run that mixes on the workers. A run of fewer
  /// takes less time on this isolate than the workers' wake.
  int parallelOps = 256;

  int _runOps = 0;

  /// Mixes the agents whose run is [run], on the workers when a pool is
  /// ready and the run has [parallelOps] records or more.
  void run(int run) {
    if (assets.generation != _gen) _newAssets();
    final target = _target;
    final slot = target == null ? -1 : target.openSlot;
    tables.poseRun
      ..run = run
      ..outSlot = slot
      ..outFrame = slot < 0 ? 0 : target!.openFrame;
    final pooled = _pooled, ops = _runOps;
    _runOps = 0;
    if (pooled != null && ops >= parallelOps) {
      pooled.run();
      pooledRuns++;
    } else {
      _serial.run();
      serialRuns++;
    }
  }

  /// Starts a pool of [n] workers, none for 0. Until it is ready the runs
  /// mix on this isolate.
  Future<void> startWorkers(int n) {
    workers = n;
    return _restart();
  }

  // alloc-cold: a pool's start
  Future<void> _restart() {
    final old = _pool;
    final retired = assets.takeRetired();
    final prev = starting;
    _pool = null;
    _pooled = null;
    _evenPooled = null;
    _oddPooled = null;
    _valuesPooled = null;
    _routingPooled = null;
    final n = workers;
    final w = _w;
    final gen = assets.generation, targetGen = _targetGen;
    final context = (assets.describe(), PoseTargetViews.describe(_target));
    final done = () async {
      // A start under way attaches to the tables that this one retires.
      await _settled(prev);
      if (old != null) await old.close();
      _closeAll(retired);
      if (n <= 0) return;
      final pool = await WorkerPool.spawn(
        w,
        workers: n,
        setup: poseSystems,
        context: context,
        onThread: raiseThreadQos,
      );
      if (!identical(w, _w) ||
          workers != n ||
          _pool != null ||
          gen != assets.generation ||
          targetGen != _targetGen) {
        await pool.close();
        return;
      }
      _pool = pool;
      _memory.pool = pool;
      final local = pool.systems.first as PoseMix;
      local.assets = _views;
      final even = pool.systems[1] as ClockStep;
      final odd = pool.systems[2] as ClockStep;
      final values = pool.systems[3] as ValueMixSystem;
      final routing = pool.systems[4] as RoutingStep;
      even.assets = _views;
      odd.assets = _views;
      values.assets = _views;
      _pooled = Schedule(w, [local], pool: pool);
      _evenPooled = Schedule(w, [even], pool: pool);
      _oddPooled = Schedule(w, [odd], pool: pool);
      _valuesPooled = Schedule(w, [values], pool: pool);
      _routingPooled = Schedule(w, [routing], pool: pool);
    }();
    late final Future<void> s;
    s = starting = done.whenComplete(() {
      if (identical(starting, s)) starting = null;
    });
    return s;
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

  // alloc-cold: tables made again
  void _newAssets() {
    _gen = assets.generation;
    _views = assets.views();
    _local.assets = _views;
    _evenStep.assets = _views;
    _oddStep.assets = _views;
    _values.assets = _views;
    if (workers > 0) {
      unawaited(_restart());
      return;
    }
    // Without a pool only a start under way reads the old tables. They are
    // freed once it has ended.
    final retired = assets.takeRetired(), prev = starting;
    if (prev == null) {
      _closeAll(retired);
      return;
    }
    unawaited(_settled(prev).then((_) => _closeAll(retired)));
  }

  static void _closeAll(List<AssetTable> tables) {
    for (final t in tables) {
      t.close();
    }
  }

  /// Makes the store again when the pool field [pool] has no room for [n]
  /// records of [id].
  void _fit(int pool, int id, int n) {
    if (_w.fitsPool(pool, id, n)) return;
    final key = _records.keys.elementAt(pool);
    var size = _records[key]!;
    while (size < n * 2) {
      size *= 2;
    }
    _remake(pool: key, size: size * 2);
  }

  // alloc-cold: a store too small
  void _remake({int? capacity, String? pool, int? size}) {
    final old = _w, oldT = tables, oldPool = _pool, prev = starting;
    if (capacity != null) _capacity = capacity;
    if (pool != null) _records[pool] = size!;
    final hw = old.highWater;
    _make(_capacity, _records);
    final t = tables;
    for (var id = 0; id < hw; id++) {
      final got = _w.spawn();
      assert(got == id);
      if (!old.isAlive(id)) continue;
      if (oldT.valueMix.has(id)) {
        _copyValues(oldT, t, id);
        continue;
      }
      if (!oldT.binding.has(id)) {
        _copyClock(oldT, t, id);
        continue;
      }
      t.binding.add(id);
      t.poseLocal.add(id);
      t.poseAbsolute.add(id);
      t.poseWorld.add(id);
      t.poseHints.add(id);
      final o = oldT.poseOut;
      t.poseOut
        ..add(id)
        ..setAt(id, o.at(id))
        ..setSlots(id, o.slots(id))
        ..setSkeleton(id, o.skeleton(id))
        ..setWrote(id, o.wrote(id))
        ..setRange(id, o.range(id))
        ..setMoved(id, o.moved(id));
      t.binding
        ..setRun(id, oldT.binding.run(id))
        ..setSkeleton(id, oldT.binding.skeleton(id));
      _pool64(
        oldT.binding.opsData,
        oldT.binding.opsOffset(id),
        oldT.binding.opsLength(id) * opWords,
        (l) => t.binding.writeOps(id, l),
      );
      _pool32(
        oldT.binding.valuesData,
        oldT.binding.valuesOffset(id),
        oldT.binding.valuesLength(id) * 8,
        (l) => t.binding.writeValues(id, l),
      );
      _pool32(
        oldT.poseLocal.jointsData,
        oldT.poseLocal.jointsOffset(id),
        oldT.poseLocal.jointsLength(id) * 8,
        (l) => t.poseLocal.writeJoints(id, l),
      );
      _pool32(
        oldT.poseAbsolute.jointsData,
        oldT.poseAbsolute.jointsOffset(id),
        oldT.poseAbsolute.jointsLength(id) * 7,
        (l) => t.poseAbsolute.writeJoints(id, l),
      );
      _pool32(
        oldT.poseWorld.jointsData,
        oldT.poseWorld.jointsOffset(id),
        oldT.poseWorld.jointsLength(id) * 7,
        (l) => t.poseWorld.writeJoints(id, l),
      );
      final h = oldT.poseHints;
      t.poseHints.writeHints(
        id,
        Int32List.fromList(
          Int32List.sublistView(
            h.hintsData,
            h.hintsOffset(id),
            h.hintsOffset(id) + h.hintsLength(id),
          ),
        ),
      );
    }
    for (var id = 0; id < hw; id++) {
      if (!old.isAlive(id)) _w.despawn(id);
    }
    t.poseRun
      ..run = oldT.poseRun.run
      ..outSlot = oldT.poseRun.outSlot
      ..outFrame = oldT.poseRun.outFrame;
    t.clockRun
      ..run = oldT.clockRun.run
      ..depth = oldT.clockRun.depth;
    _local = PoseMix(t, _views, target: _targetViews);
    _serial = Schedule(_w, [_local]);
    _clocks();
    _pool = null;
    _pooled = null;
    _evenPooled = null;
    _oddPooled = null;
    _valuesPooled = null;
    _routingPooled = null;
    unawaited(() async {
      await _settled(prev);
      await oldPool?.close();
      await old.close();
    }());
    if (workers > 0) unawaited(_restart());
  }

  /// Copies the value records and outputs of [id] from [a] into [b].
  // alloc-cold: a store too small
  static void _copyValues(PosesTables a, PosesTables b, int id) {
    b.valueMix.add(id);
    b.valueOut.add(id);
    b.valueMix
      ..setRun(id, a.valueMix.run(id))
      ..setLayers(id, a.valueMix.layers(id));
    _pool32(
      a.valueMix.valsData,
      a.valueMix.valsOffset(id),
      a.valueMix.valsLength(id) * 8,
      (l) => b.valueMix.writeVals(id, l),
    );
    b.valueOut.setCount(id, a.valueOut.count(id));
    _pool64(
      a.valueMix.opsData,
      a.valueMix.opsOffset(id),
      a.valueMix.opsLength(id) * valueWords,
      (l) => b.valueMix.writeOps(id, l),
    );
    _pool64(
      a.valueOut.outData,
      a.valueOut.outOffset(id),
      a.valueOut.outLength(id) * valueWords,
      (l) => b.valueOut.writeOut(id, l),
    );
  }

  /// Copies the clock or the chore time of [id] from [a] into [b].
  // alloc-cold: a store too small
  static void _copyClock(PosesTables a, PosesTables b, int id) {
    b.choreTimeA.add(id);
    b.choreTimeA
      ..setT(id, a.choreTimeA.t(id))
      ..setRun(id, a.choreTimeA.run(id));
    if (a.rootClock.has(id)) {
      final x = a.rootClock, y = b.rootClock..add(id);
      y
        ..setTime(id, x.time(id))
        ..setLength(id, x.length(id))
        ..setScale(id, x.scale(id))
        ..setScene(id, x.scene(id))
        ..setOwn(id, x.own(id))
        ..setFlags(id, x.flags(id))
        ..setNextFlags(id, x.nextFlags(id))
        ..setEvents(id, x.events(id));
      for (var k = 0; k < 5; k++) {
        y.setFade(id, k, x.fade(id, k));
      }
      for (var k = 0; k < 3; k++) {
        y.setNext(id, k, x.next(id, k));
      }
    }
    if (!a.clock.has(id)) return;
    if (a.routing.has(id)) {
      b.routing
        ..add(id)
        ..setBits(id, a.routing.bits(id));
      b.weight
        ..add(id)
        ..setW(id, a.weight.w(id))
        ..setT(id, a.weight.t(id))
        ..setA(id, a.weight.a(id));
    }
    if (a.soundClock.has(id)) {
      b.soundClock
        ..add(id)
        ..setOrder(id, a.soundClock.order(id));
    }
    b.clock.add(id);
    b.choreTimeB.add(id);
    b.choreTimeB
      ..setT(id, a.choreTimeB.t(id))
      ..setRun(id, a.choreTimeB.run(id));
    final x = a.clock, y = b.clock;
    y
      ..setTime(id, x.time(id))
      ..setOwn(id, x.own(id))
      ..setAdditive(id, x.additive(id))
      ..setChoreTime(id, x.choreTime(id))
      ..setLength(id, x.length(id))
      ..setChore(id, x.chore(id))
      ..setDepth(id, x.depth(id))
      ..setFlags(id, x.flags(id));
    for (var k = 0; k < 3; k++) {
      y
        ..setCurves(id, k, x.curves(id, k))
        ..setHints(id, k, x.hints(id, k));
    }
  }

  static void _pool64(
    Float64List data,
    int at,
    int n,
    void Function(Float64List) write,
  ) => write(Float64List.fromList(Float64List.sublistView(data, at, at + n)));

  static void _pool32(
    Float32List data,
    int at,
    int n,
    void Function(Float32List) write,
  ) => write(Float32List.fromList(Float32List.sublistView(data, at, at + n)));

  /// Closes the pool, the store and the asset tables once a start under way
  /// has ended.
  Future<void> close() async {
    _closed = true;
    _finalizer.detach(this);
    // A start under way drops its pool when the count of workers changed.
    workers = 0;
    await _settled(starting);
    final pool = _pool;
    _pool = null;
    _pooled = null;
    _evenPooled = null;
    _oddPooled = null;
    _valuesPooled = null;
    _routingPooled = null;
    await pool?.close();
    await _w.close();
    assets.close();
  }
}

/// The native memory of a [ChorePoses].
final class _PoseMemory {
  FrameWriter? writer;
  WorkerPool? pool;
  PoseAssets? assets;

  void free() {
    final p = pool, w = writer;
    unawaited(() async {
      await p?.close();
      await w?.close();
    }());
    assets?.close();
  }
}

/// The systems of a pool over [store]: [PoseMix] and the even and odd
/// [ClockStep]. [context] holds the asset tables' descriptors and the
/// target's addresses.
/// The systems of a pool over [store]: [PoseMix], the even and odd
/// The systems of a pool over [store], [PoseMix], the even and odd
/// [ClockStep], [ValueMixSystem] and [RoutingStep]. [context] holds the asset
/// tables' descriptors.
List<ChunkSystem> poseSystems(FrameStore store, Object? context) {
  final t = PosesTables(store);
  final (assets, target) = context! as (List<Object?>, (List<int>, int)?);
  final a = PoseAssetViews.attach(assets.cast<AssetDescriptor>());
  return [
    PoseMix(t, a, target: PoseTargetViews.attach(target)),
    ClockStep(t, a, odd: false),
    ClockStep(t, a, odd: true),
    ValueMixSystem(t, a),
    RoutingStep(t),
  ];
}
