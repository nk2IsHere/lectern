import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'bucket_step.dart';
import 'emitter.dart';
import 'fill.dart';
import 'fill_step.dart';
import 'particles.g.dart';
import 'sprites.dart';

/// The elements of a particle's record in the `f` pool.
const pX = 0, pY = 1, pZ = 2, vX = 3, vY = 4, vZ = 5;
const qX = 6, qY = 7, qZ = 8, qW = 9;

/// The elements of a particle's record in the `d` pool.
const dSizeX = 0, dSizeY = 1, dLife = 2, dAge = 3, dRotation = 4;
const dRotationSpeed = 5, dR = 6, dG = 7, dB = 8, dA = 9, dAnimRow = 10;
const dBounce = 11, dFrameRate = 12, dFillRotation = 13, dFillCos = 14;
const dFillSin = 15, dFrameIndex = 16, dEmitter = 17;

const fWords = ParticlesTable.fStride, dWords = ParticlesTable.dStride;

/// The pools of the buckets' deaths and of the emitters' planes.
const _deadPool = 2, _planesPool = 3;

/// The elements of an emitter's `step` column.
const eTimeScale = 0, eLifeUpdate = 1, eSpeedWeight = 2, eDrag = 3;
const eDragBySpeed = 4, eBounce = 5, eAccelerationX = 6, eTeleportX = 9;

/// The elements of an emitter's `look` column.
const lVisible = 0, lSort = 1, lFadeNearStart = 2, lFadeNearEnd = 3;
const lFadeFarStart = 4, lFadeFarEnd = 5, lGlobalAlpha = 6;
const lGlobalIntensity = 7, lCameraBias = 8, lGeometryScale = 9;
const lGeometryRotation = 10, lRotationPP = 11, lColorCorrection = 12;
const lLighting = 13, lTintX = 14, lRadiusBias = 18, lReach = 19;

/// Copies [n] records of [f] and [d] from the elements at [fFrom] and [dFrom]
/// to those at [fTo] and [dTo], first element first.
@pragma('vm:prefer-inline')
void copyRecords(
  Float32List f,
  int fTo,
  int fFrom,
  Float64List d,
  int dTo,
  int dFrom,
  int n,
) {
  // Element by element: setRange on the store's lists allocates.
  for (var k = 0; k < n * fWords; k++) {
    f[fTo + k] = f[fFrom + k];
  }
  for (var k = 0; k < n * dWords; k++) {
    d[dTo + k] = d[dFrom + k];
  }
}

/// Minecraft2.exe's live particles in a store of their own
/// (`particles.yaml`). Each bucket and each emitter has one entity with
/// its records. Only this isolate writes the store and no reader attaches.
/// It keeps the slot of its first frame bound for its life.
final class ParticleStore {
  // alloc-cold: once per frame's particles or test
  ParticleStore({int capacity = 64, int records = 4096}) : _workers = workers {
    _finalizer.attach(this, _memory, detach: this);
    _memory.sprites = sprites;
    _make(capacity, records, 256);
  }

  /// The worker isolates of each store made from now on, 0 for none, which
  /// is the default unless `MCSM_BUILD_WORKERS` is set. The store's isolate
  /// steps the buckets alone until the pool has started, with the same
  /// bytes.
  static int workers = _workersSet ?? 0;

  /// Runs on each worker's thread as it leaves its event loop, such as a
  /// raise of the thread's priority. A top-level or static function.
  static void Function()? onWorkerThread;

  /// The least live particles of a step that runs on the workers. A step of
  /// fewer stays on the store's isolate, where the stage's hand-off to the
  /// workers would cost more than the step.
  static int parallelParticles = 2048;

  /// The workers of this store's pools, [workers] when it was made.
  final int _workers;

  late FrameWriter _w;
  late S2particlesTables tables;
  late BucketStep _step;
  late FillStep _fill;
  late Schedule _schedule, _fills;
  Schedule? _pooled, _pooledFills;
  WorkerPool? _pool;

  /// The sprite runs table of the last pool started.
  int _spawnedTables = 0;

  /// The records of the buckets that want a fill.
  int _wanted = 0;

  /// The start of the pool of the current store, null once it has ended.
  Future<void>? _starting;
  int _capacity = 0, _records = 0, _planeRecords = 0;

  /// The live particles of the buckets at the last [_write].
  int _live = 0;

  /// The steps that ran on the workers, for tests.
  int pooledSteps = 0;

  /// The frame runs of the emitters' sprites.
  // alloc: once per store
  final sprites = SpriteRuns();

  /// The emitter of each emitter entity, null for other ids.
  final emitters = <Emitter?>[];

  /// 1 for a bucket's entity and 2 for an emitter's, by id.
  var _kinds = Uint8List(0);

  /// Stores made so far.
  int stores = 0;

  final _memory = _StoreMemory();
  static final _finalizer = Finalizer<_StoreMemory>((m) => m.free());

  // alloc-cold: a store and its tables
  void _make(int capacity, int records, int planeRecords) {
    _w = FrameWriter.create(
      s2particlesSchema,
      capacity: capacity,
      pools: {
        'Particles.f': records,
        'Particles.d': records,
        'Bucket.dead': records,
        'Emitter.planes': planeRecords,
      },
      slots: 2,
    );
    _w.begin(1);
    tables = S2particlesTables(_w);
    _step = BucketStep(tables);
    _schedule = Schedule(_w, [_step]);
    _fill = FillStep(tables, sprites.runs);
    _fills = Schedule(_w, [_fill]);
    _pooled = _pooledFills = null;
    _pool = null;
    _memory.writer = _w;
    if (_workers > 0) _spawnPool(_w);
    _capacity = capacity;
    _records = records;
    _planeRecords = planeRecords;
    if (_kinds.length < capacity) {
      _kinds = Uint8List(capacity)..setAll(0, _kinds);
    }
    stores++;
  }

  // alloc-cold: a pool starts once per store
  void _spawnPool(FrameWriter w) {
    final tables = _spawnedTables = sprites.tables;
    late final Future<void> s;
    s = _starting =
        WorkerPool.spawn(
              w,
              workers: _workers,
              setup: particleSystems,
              context: sprites.table.describe(),
              onThread: onWorkerThread,
            )
            .then((pool) async {
              if (!identical(w, _w) || tables != sprites.tables) {
                await pool.close();
                return;
              }
              _pool = pool;
              _pooled = Schedule(w, [pool.systems[0]], pool: pool);
              _pooledFills = Schedule(w, [pool.systems[1]], pool: pool);
            })
            .whenComplete(() {
              if (identical(_starting, s)) _starting = null;
            });
    unawaited(s);
  }

  /// Completes once the pool of the current store has started or failed to.
  Future<void> ready() => _settled(_starting);

  /// The records' place, velocity and quaternion.
  Float32List get f => tables.particles.fData;

  /// The records' other values.
  Float64List get d => tables.particles.dData;

  /// The live records of [id].
  int count(int id) => tables.particles.count(id);

  /// The first element of [id]'s first record in [f].
  int fAt(int id) => tables.particles.fOffset(id);

  /// The first element of [id]'s first record in [d].
  int dAt(int id) => tables.particles.dOffset(id);

  void setCount(int id, int n) => tables.particles.setCount(id, n);

  /// A new bucket's entity, with [local] for a bucket in its emitter's
  /// space.
  int spawnBucket({required bool local}) {
    final id = _spawn(1);
    tables.bucket
      ..add(id)
      ..setLocal(id, local ? 1 : 0);
    return id;
  }

  /// A new entity for the spawns of [e].
  int spawnEmitter(Emitter e) {
    final id = _spawn(2);
    tables.emitter.add(id);
    emitters[id] = e;
    return id;
  }

  int _spawn(int kind) {
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(_capacity * 2, _records, _planeRecords);
    }
    final id = _w.spawn();
    tables.particles.add(id);
    while (emitters.length <= id) {
      // alloc: a higher entity than any before
      emitters.add(null);
    }
    _kinds[id] = kind;
    return id;
  }

  /// Lets the entity [id] go with its records.
  void despawn(int id) {
    _w.despawn(id);
    emitters[id] = null;
    _kinds[id] = 0;
  }

  /// Gives [id] room for [n] records. Its live records keep their values.
  /// The pools of [f] and [d] may move.
  void reserve(int id, int n) {
    final t = tables.particles;
    final had = t.fLength(id);
    if (n <= had) return;
    final want = math.max(n, math.max(2 * had, 16));
    if (!_w.fitsPool(0, id, want) || !_w.fitsPool(1, id, want)) {
      _remake(
        _capacity,
        math.max(2 * _records, _records + want),
        _planeRecords,
      );
    }
    tables.particles
      ..resizeF(id, want)
      ..resizeD(id, want);
  }

  /// Runs the bucket simulation of every bucket for a frame of [dt]
  /// seconds. A step that runs ends the kills of every emitter.
  void simulate(double dt) {
    if (math.min(dt, 1.0) == 0) return;
    _write(dt);
    final pooled = _pooled;
    if (pooled != null && _live >= parallelParticles) {
      pooled.run();
      pooledSteps++;
    } else {
      _schedule.run();
    }
    _deaths();
    final es = emitters;
    for (var i = 0; i < es.length; i++) {
      es[i]?.killPending = false;
    }
  }

  /// Runs the bucket simulation of bucket [id] alone.
  void simulateOne(int id, double dt) {
    _write(dt);
    _step.runBucket(id);
    _deaths();
  }

  /// Writes the emitters' values and the buckets' [dt] for a step. The
  /// pools grow first: a store made again keeps their lengths, not the
  /// values written here.
  void _write(double dt) {
    final top = _w.highWater, kinds = _kinds, es = emitters;
    // The tables are read again for each entity: a reserve may make the
    // store again.
    for (var id = 0; id < top; id++) {
      if (kinds[id] == 1) {
        final n = tables.particles.count(id);
        if (tables.bucket.deadLength(id) < n) _reserveDead(id, n);
      } else if (kinds[id] == 2) {
        final n = es[id]!.group?.planes.length ?? 0;
        if (tables.emitter.planesLength(id) != n) _reservePlanes(id, n);
      }
    }
    final bt = tables.bucket, et = tables.emitter, planes = et.planesData;
    final pt = tables.particles;
    var live = 0;
    for (var id = 0; id < top; id++) {
      if (kinds[id] == 1) {
        bt
          ..setDeaths(id, 0)
          ..setDt(id, dt);
        live += pt.count(id);
        continue;
      }
      if (kinds[id] != 2) continue;
      final e = es[id]!, k = e.keys;
      final acc = k.acceleration.storage, tp = e.teleport.storage;
      et
        ..setKill(id, e.killPending ? 1 : 0)
        ..setStep(id, eTimeScale, e.timeScale)
        ..setStep(id, eLifeUpdate, k.lifeUpdate)
        ..setStep(id, eSpeedWeight, k.speedWeight)
        ..setStep(id, eDrag, k.drag)
        ..setStep(id, eDragBySpeed, k.dragBySpeed)
        ..setStep(id, eBounce, k.globalBounce);
      for (var c = 0; c < 3; c++) {
        et
          ..setStep(id, eAccelerationX + c, acc[c])
          ..setStep(id, eTeleportX + c, tp[c]);
      }
      final ps = e.group?.planes;
      if (ps == null) continue;
      var o = et.planesOffset(id);
      for (var j = 0; j < ps.length; j++) {
        final pl = ps[j], n = pl.normal.storage;
        planes
          ..[o] = n[0]
          ..[o + 1] = n[1]
          ..[o + 2] = n[2]
          ..[o + 3] = pl.d
          ..[o + 4] = pl.bounce
          ..[o + 5] = pl.lifeDrain;
        o += EmitterTable.planesStride;
      }
    }
    _live = live;
  }

  // alloc-cold: a bucket with more particles than its dead list holds
  void _reserveDead(int id, int n) {
    final want = math.max(n, math.max(2 * tables.bucket.deadLength(id), 16));
    if (!_w.fitsPool(_deadPool, id, want)) {
      _remake(
        _capacity,
        math.max(2 * _records, _records + want),
        _planeRecords,
      );
    }
    tables.bucket.resizeDead(id, want);
  }

  // alloc-cold: an emitter whose Particle Group has other planes
  void _reservePlanes(int id, int n) {
    if (!_w.fitsPool(_planesPool, id, n)) {
      _remake(_capacity, _records, math.max(2 * _planeRecords, n * 2));
    }
    tables.emitter.resizePlanes(id, n);
  }

  /// Asks the next [fill] to fill bucket [id] with [layout] for the view at
  /// [position] looking along [forward] (in the bucket's space), with the
  /// sprite runs of [sprite] and the gain [gain], into the native block at
  /// [address] with room for all its records.
  void wantFill(
    int id,
    ParticleLayout layout,
    Float32List position,
    Float32List forward,
    int sprite,
    double gain,
    int address,
  ) {
    final b = tables.bucket;
    b
      ..setWant(id, 1)
      ..setForm(id, fillForm(layout))
      ..setSprite(id, sprite)
      ..setFill(id, 6, gain)
      ..setFill(id, 7, address + 0.0);
    for (var c = 0; c < 3; c++) {
      b
        ..setFill(id, c, position[c])
        ..setFill(id, 3 + c, forward[c]);
    }
    _wanted += tables.particles.count(id);
  }

  /// Fills the buckets that want a fill, on the workers from
  /// [parallelParticles] records on.
  void fill() {
    if (_workers > 0 && _spawnedTables != sprites.tables) _restartPool();
    final pooled = _pooledFills;
    if (pooled != null && _wanted >= parallelParticles) {
      pooled.run();
      pooledSteps++;
    } else {
      _fill.runs = sprites.runs;
      _fills.run();
    }
    _wanted = 0;
  }

  /// The particles that bucket [id]'s last fill wrote.
  int drawn(int id) => tables.bucket.drawn(id);

  // alloc-cold: a sprite runs table made again
  /// Starts a pool whose workers read the current sprite runs. The old pool
  /// closes first, then the old tables are freed.
  void _restartPool() {
    final old = _pool, start = _starting;
    _pool = null;
    _pooled = _pooledFills = null;
    _starting = null;
    unawaited(() async {
      await _settled(start);
      await old?.close();
      sprites.freeOld();
    }());
    _spawnPool(_w);
  }

  /// Writes the values that the boxes and the fills read for every emitter,
  /// before the frame's boxes.
  void writeLooks() {
    final top = _w.highWater, kinds = _kinds, es = emitters;
    final et = tables.emitter;
    for (var id = 0; id < top; id++) {
      if (kinds[id] != 2) continue;
      final e = es[id]!, k = e.keys, tint = k.tint.storage;
      et
        ..setLook(id, lVisible, e.visible ? 1 : 0)
        ..setLook(id, lSort, k.sort + 0.0)
        ..setLook(id, lFadeNearStart, k.fadeNearStart)
        ..setLook(id, lFadeNearEnd, k.fadeNearEnd)
        ..setLook(id, lFadeFarStart, k.fadeFarStart)
        ..setLook(id, lFadeFarEnd, k.fadeFarEnd)
        ..setLook(id, lGlobalAlpha, k.globalAlpha)
        ..setLook(id, lGlobalIntensity, k.globalIntensity)
        ..setLook(id, lCameraBias, k.cameraBias)
        ..setLook(id, lGeometryScale, k.geometryScale)
        ..setLook(id, lGeometryRotation, k.geometryRotation)
        ..setLook(id, lRotationPP, k.geometryRotationPP ? 1 : 0)
        ..setLook(id, lColorCorrection, k.colorCorrection)
        ..setLook(id, lLighting, k.lightingContribution);
      for (var c = 0; c < 4; c++) {
        et.setLook(id, lTintX + c, tint[c]);
      }
      et
        ..setLook(id, lRadiusBias, k.radiusBias)
        ..setLook(id, lReach, e.offsetReach);
    }
  }

  /// Takes each death that the step listed from its emitter's live count.
  void _deaths() {
    final top = _w.highWater, kinds = _kinds, es = emitters;
    final b = tables.bucket, dead = b.deadData;
    for (var id = 0; id < top; id++) {
      if (kinds[id] != 1) continue;
      final n = b.deaths(id);
      if (n == 0) continue;
      final o = b.deadOffset(id);
      for (var i = 0; i < n; i++) {
        es[dead[o + i]]!.live--;
      }
      b.setDeaths(id, 0);
    }
  }

  // alloc-cold: a store whose entities or pools are full
  /// Makes the store again with room for [capacity] entities, [records]
  /// records per particle pool and [planeRecords] planes. Each entity keeps
  /// its id, its records and the lengths of its other pools. The values of
  /// the emitters and the buckets' deaths are not kept: [_write] writes them
  /// before each step.
  void _remake(int capacity, int records, int planeRecords) {
    final old = _w, ot = tables.particles, ob = tables.bucket;
    final oe = tables.emitter;
    final top = old.highWater;
    final counts = Int32List(top), lengths = Int32List(top);
    final others = Int32List(top), locals = Uint8List(top);
    final fs = <Float32List?>[], ds = <Float64List?>[];
    for (var id = 0; id < top; id++) {
      if (_kinds[id] == 0) {
        fs.add(null);
        ds.add(null);
        continue;
      }
      counts[id] = ot.count(id);
      lengths[id] = ot.fLength(id);
      if (_kinds[id] == 1) {
        locals[id] = ob.local(id);
        others[id] = ob.deadLength(id);
      } else {
        others[id] = oe.planesLength(id);
      }
      final fo = ot.fOffset(id), dof = ot.dOffset(id), n = counts[id];
      fs.add(Float32List.fromList(ot.fData.sublist(fo, fo + n * fWords)));
      ds.add(Float64List.fromList(ot.dData.sublist(dof, dof + n * dWords)));
    }
    _memory.writer = null;
    // The old store closes once its pool's start has ended. That start
    // closes the pool that it made for the old store.
    final start = _starting;
    _starting = null;
    unawaited(() async {
      await _settled(start);
      await old.close();
    }());
    _make(math.max(capacity, top), records, planeRecords);
    final t = tables.particles;
    for (var id = 0; id < top; id++) {
      final got = _w.spawn();
      assert(got == id);
      if (_kinds[id] == 0) continue;
      t.add(id);
      if (_kinds[id] == 1) {
        tables.bucket
          ..add(id)
          ..setLocal(id, locals[id])
          ..resizeDead(id, others[id]);
      } else {
        tables.emitter
          ..add(id)
          ..resizePlanes(id, others[id]);
      }
      t
        ..resizeF(id, lengths[id])
        ..resizeD(id, lengths[id])
        ..setCount(id, counts[id]);
      t.fData.setAll(t.fOffset(id), fs[id]!);
      t.dData.setAll(t.dOffset(id), ds[id]!);
    }
    for (var id = 0; id < top; id++) {
      if (_kinds[id] == 0) _w.despawn(id);
    }
  }

  /// Closes the store.
  Future<void> close() async {
    _finalizer.detach(this);
    _memory.writer = null;
    await _settled(_starting);
    await _w.close();
    sprites.close();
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
}

/// The systems of a [ParticleStore]'s pool over [store], on its isolate and
/// on each worker.
List<ChunkSystem> particleSystems(FrameStore store, Object? context) {
  final t = S2particlesTables(store);
  return [
    BucketStep(t),
    FillStep(t, RunTable(AssetTable.attach(context! as AssetDescriptor))),
  ];
}

final _workersSet = int.tryParse(
  Platform.environment['MCSM_BUILD_WORKERS'] ?? '',
);

/// The native memory of a [ParticleStore].
final class _StoreMemory {
  FrameWriter? writer;
  SpriteRuns? sprites;

  void free() {
    final w = writer;
    if (w != null) unawaited(w.close());
    sprites?.close();
  }
}
