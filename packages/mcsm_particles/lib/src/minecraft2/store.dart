import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'bucket_step.dart';
import 'emitter.dart';
import 'particles.g.dart';

/// The elements of a particle's record in the `f` pool.
const pX = 0, pY = 1, pZ = 2, vX = 3, vY = 4, vZ = 5;
const qX = 6, qY = 7, qZ = 8, qW = 9;

/// The elements of a particle's record in the `d` pool.
const dSizeX = 0, dSizeY = 1, dLife = 2, dAge = 3, dRotation = 4;
const dRotationSpeed = 5, dR = 6, dG = 7, dB = 8, dA = 9, dAnimRow = 10;
const dBounce = 11, dFrameRate = 12, dFillRotation = 13, dFillCos = 14;
const dFillSin = 15, dFrameIndex = 16, dEmitter = 17;

const fWords = ParticlesTable.fStride, dWords = ParticlesTable.dStride;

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
  ParticleStore({int capacity = 64, int records = 4096}) {
    _finalizer.attach(this, _memory, detach: this);
    _make(capacity, records);
  }

  late FrameWriter _w;
  late S2particlesTables tables;
  late BucketStep _step;
  late Schedule _schedule;
  int _capacity = 0, _records = 0;

  /// The emitter of each emitter entity, null for other ids.
  final emitters = <Emitter?>[];

  /// 1 for a bucket's entity and 2 for an emitter's, by id.
  var _kinds = Uint8List(0);

  /// Stores made so far.
  int stores = 0;

  final _memory = _StoreMemory();
  static final _finalizer = Finalizer<_StoreMemory>((m) => m.free());

  // alloc-cold: a store and its tables
  void _make(int capacity, int records) {
    _w = FrameWriter.create(
      s2particlesSchema,
      capacity: capacity,
      pools: {'Particles.f': records, 'Particles.d': records},
      slots: 2,
    );
    _w.begin(1);
    tables = S2particlesTables(_w);
    _step = BucketStep(tables, emitters);
    _schedule = Schedule(_w, [_step]);
    _memory.writer = _w;
    _capacity = capacity;
    _records = records;
    if (_kinds.length < capacity) {
      _kinds = Uint8List(capacity)..setAll(0, _kinds);
    }
    stores++;
  }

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
    emitters[id] = e;
    return id;
  }

  int _spawn(int kind) {
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(_capacity * 2, _records);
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
      _remake(_capacity, math.max(2 * _records, _records + want));
    }
    tables.particles
      ..resizeF(id, want)
      ..resizeD(id, want);
  }

  /// Runs the bucket simulation of every bucket for a frame of [dt]
  /// seconds. A step that runs ends the kills of every emitter.
  void simulate(double dt) {
    if (math.min(dt, 1.0) == 0) return;
    _step.dt = dt;
    _schedule.run();
    final es = emitters;
    for (var i = 0; i < es.length; i++) {
      es[i]?.killPending = false;
    }
  }

  /// Runs the bucket simulation of bucket [id] alone.
  void simulateOne(int id, double dt) {
    _step.dt = dt;
    _step.runBucket(id);
  }

  // alloc-cold: a store whose entities or pools are full
  /// Makes the store again with room for [capacity] entities and [records]
  /// records per pool. Each entity keeps its id and its records.
  void _remake(int capacity, int records) {
    final old = _w, ot = tables.particles, ob = tables.bucket;
    final top = old.highWater;
    final counts = Int32List(top), lengths = Int32List(top);
    final locals = Uint8List(top);
    final fs = <Float32List?>[], ds = <Float64List?>[];
    for (var id = 0; id < top; id++) {
      if (_kinds[id] == 0) {
        fs.add(null);
        ds.add(null);
        continue;
      }
      counts[id] = ot.count(id);
      lengths[id] = ot.fLength(id);
      if (_kinds[id] == 1) locals[id] = ob.local(id);
      final fo = ot.fOffset(id), dof = ot.dOffset(id), n = counts[id];
      fs.add(Float32List.fromList(ot.fData.sublist(fo, fo + n * fWords)));
      ds.add(Float64List.fromList(ot.dData.sublist(dof, dof + n * dWords)));
    }
    _memory.writer = null;
    unawaited(old.close());
    _make(math.max(capacity, top), records);
    final t = tables.particles;
    for (var id = 0; id < top; id++) {
      final got = _w.spawn();
      assert(got == id);
      if (_kinds[id] == 0) continue;
      t.add(id);
      if (_kinds[id] == 1) {
        tables.bucket
          ..add(id)
          ..setLocal(id, locals[id]);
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
    await _w.close();
  }
}

/// The native memory of a [ParticleStore].
final class _StoreMemory {
  FrameWriter? writer;

  void free() {
    final w = writer;
    if (w != null) unawaited(w.close());
  }
}
