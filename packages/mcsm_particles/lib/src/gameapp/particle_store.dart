part of 'emitter.dart';

/// GameApp.exe's live particles in a store of their own (`particles.yaml`).
/// Each emitter has one entity whose records are the particles of its
/// bucket, one pool per field. Only this isolate writes the store and no
/// reader attaches. It keeps the slot of its first frame bound for its
/// life.
final class EmitterStore {
  // alloc-cold: once per session's particles or test
  EmitterStore({int capacity = 64, int records = 4096})
    : _workers = ParticleWorkers.workers,
      _least = ParticleWorkers.parallelParticles {
    _finalizer.attach(this, _memory, detach: this);
    _memory.curves = curves;
    _make(capacity, records);
  }

  /// The store of the emitters that are made without one.
  static final shared = EmitterStore();

  late FrameWriter _w;
  late S1particlesTables tables;
  late _BucketStep _step;
  late _FillStep _fill;
  late Schedule _schedule, _fills;
  Schedule? _pooled, _pooledFills;
  WorkerPool? _pool;
  int _capacity = 0, _records = 0;

  /// The curves of the store's emitters.
  // alloc: once per store
  final curves = CurveTable();

  /// The curve table of the last pool started.
  int _spawnedTables = 0;

  /// The live particles of the emitters that want a fill.
  int _wanted = 0;

  /// The workers of this store's pools, [ParticleWorkers.workers] when it
  /// was made.
  final int _workers;

  /// The least live particles of a step on the workers, as
  /// [ParticleWorkers.parallelParticles] was when the store was made.
  final int _least;

  /// The start of the pool of the current store, null once it has ended.
  Future<void>? _starting;

  /// The steps that ran on the workers, for tests.
  int pooledSteps = 0;

  /// Completes once the pool of the current store has started or failed to.
  Future<void> ready() => _settled(_starting);

  /// Moves each time a range of an entity moves.
  int moves = 0;

  /// Stores made so far.
  int stores = 0;

  /// The emitter of each entity, null for a free id.
  final emitters = <ParticleEmitter?>[];

  final _memory = _StoreMemory();
  static final _finalizer = Finalizer<_StoreMemory>((m) => m.free());

  // alloc-cold: a store and its tables
  void _make(int capacity, int records) {
    _w = FrameWriter.create(
      s1particlesSchema,
      capacity: capacity,
      pools: {
        for (final f in s1particlesSchema.components[0].fields)
          if (f.pool) 'Particles.${f.name}': records,
      },
      slots: 2,
    );
    _w.begin(1);
    tables = S1particlesTables(_w);
    _step = _BucketStep(tables);
    _schedule = Schedule(_w, [_step]);
    _fill = _FillStep(tables, curves.reader);
    _fills = Schedule(_w, [_fill]);
    _pooled = _pooledFills = null;
    _pool = null;
    _memory.writer = _w;
    if (_workers > 0) _spawnPool(_w);
    _capacity = capacity;
    _records = records;
    moves++;
    stores++;
  }

  // alloc-cold: a pool starts once per store
  void _spawnPool(FrameWriter w) {
    final tables = _spawnedTables = curves.tables;
    late final Future<void> s;
    s = _starting =
        WorkerPool.spawn(
              w,
              workers: _workers,
              setup: emitterSystems,
              context: curves.table.describe(),
              onThread: ParticleWorkers.onThread,
            )
            .then((pool) async {
              if (!identical(w, _w) || tables != curves.tables) {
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

  /// Waits for [f] to end, without its error.
  static Future<void> _settled(Future<void>? f) async {
    if (f == null) return;
    try {
      await f;
    } on Object {
      return;
    }
  }

  /// Writes [e]'s look values and [camera] into its columns, with the
  /// address [address] of the block that takes its quads.
  void _writeFill(ParticleEmitter e, ParticleCamera camera, int address) {
    e._writeLook();
    final t = tables.particles, id = e.id;
    _writeVector(t, id, 0, camera.position);
    _writeVector(t, id, 3, camera.forward);
    _writeVector(t, id, 6, camera.right);
    _writeVector(t, id, 9, camera.up);
    t.setFill(id, 12, address + 0.0);
  }

  static void _writeVector(ParticlesTable t, int id, int at, Vector3 v) {
    final st = v.storage;
    for (var c = 0; c < 3; c++) {
      t.setFill(id, at + c, st[c]);
    }
  }

  /// Asks the next [fill] to fill [e] for [camera] into the native block
  /// at [address] with room for all its particles.
  void wantFill(ParticleEmitter e, ParticleCamera camera, int address) {
    _writeFill(e, camera, address);
    tables.particles.setWant(e.id, 1);
    _wanted += tables.particles.count(e.id);
  }

  /// Fills the emitters that want a fill, on the workers from [_least]
  /// particles on.
  void fill() {
    if (_workers > 0 && _spawnedTables != curves.tables) _restartPool();
    final pooled = _pooledFills;
    if (pooled != null && _wanted >= _least) {
      pooled.run();
      pooledSteps++;
      ParticleWorkers.stages++;
    } else {
      _fill.curves = curves.reader;
      _fills.run();
    }
    _wanted = 0;
  }

  /// The quads that emitter [id]'s last fill wrote.
  int drawn(int id) => tables.particles.drawn(id);

  // alloc-cold: a curve table made again
  /// Starts a pool whose workers read the current curve table. The old pool
  /// closes first, then the old tables are freed.
  void _restartPool() {
    final old = _pool, start = _starting;
    _pool = null;
    _pooled = _pooledFills = null;
    _starting = null;
    unawaited(() async {
      await _settled(start);
      await old?.close();
      curves.freeOld();
    }());
    _spawnPool(_w);
  }

  /// A new entity for the particles of [e].
  int spawn(ParticleEmitter e) {
    if (_w.highWater == _capacity && _w.live == _capacity) {
      _remake(_capacity * 2, _records);
    }
    final id = _w.spawn();
    tables.particles.add(id);
    while (emitters.length <= id) {
      // alloc: a higher entity than any before
      emitters.add(null);
    }
    emitters[id] = e;
    return id;
  }

  /// Gives [id] room for [n] records in every pool. Its live records keep
  /// their values. Moves [moves] when a range moves.
  void reserve(int id, int n) {
    final t = tables.particles;
    final had = t.lifeLength(id);
    if (n <= had) return;
    final want = math.max(n, math.max(2 * had, 16));
    var fits = true;
    for (var p = 0; p < _pools; p++) {
      fits = fits && _w.fitsPool(p, id, want);
    }
    if (!fits) _remake(_capacity, math.max(2 * _records, _records + want));
    for (var p = 0; p < _pools; p++) {
      _w.resizePool(p, id, want);
    }
    moves++;
  }

  static const _pools = 15;

  /// Runs the bucket simulation of every emitter that its update stepped
  /// in this frame for [dt] seconds and clears their marks.
  void simulate(double dt) {
    final t = tables.particles, top = _w.highWater, es = emitters;
    var live = 0;
    for (var id = 0; id < top; id++) {
      final e = es[id];
      if (e == null || t.stepped(id) == 0) continue;
      e._writeStep(dt);
      live += t.count(id);
    }
    final pooled = _pooled;
    if (pooled != null && live >= _least) {
      pooled.run();
      pooledSteps++;
      ParticleWorkers.stages++;
    } else {
      _schedule.run();
    }
    for (var id = 0; id < top; id++) {
      final e = es[id];
      if (e == null || t.stepped(id) == 0) continue;
      t.setStepped(id, 0);
      e._teleport.setZero();
    }
  }

  /// Runs the bucket simulation of the emitter [id] alone.
  void _simulateOne(int id) => _step.runOne(id);

  // alloc-cold: a store whose entities or pools are full
  /// Makes the store again with room for [capacity] entities and [records]
  /// records per pool. Each entity keeps its id and its records.
  void _remake(int capacity, int records) {
    final ot = tables.particles, top = _w.highWater;
    final saved = <List<Object>?>[];
    final counts = Int32List(top), lengths = Int32List(top);
    final stepped = Uint8List(top);
    for (var id = 0; id < top; id++) {
      if (emitters[id] == null) {
        saved.add(null);
        continue;
      }
      counts[id] = ot.count(id);
      stepped[id] = ot.stepped(id);
      lengths[id] = ot.lifeLength(id);
      final o = ot.lifeOffset(id), n = counts[id];
      saved.add([
        for (final (data, k) in _columns(ot))
          switch (data) {
            final Float32List l => l.sublist(o * k, (o + n) * k),
            final Float64List l => l.sublist(o * k, (o + n) * k),
            final Int32List l => l.sublist(o * k, (o + n) * k),
            final Uint8List l => l.sublist(o * k, (o + n) * k),
            _ => throw StateError('pool type'),
          },
      ]);
    }
    final old = _w, start = _starting;
    _memory.writer = null;
    _starting = null;
    // The old store closes once its pool's start has ended. That start
    // closes the pool that it made for the old store.
    unawaited(() async {
      await _settled(start);
      await old.close();
    }());
    _make(math.max(capacity, top), records);
    final t = tables.particles;
    for (var id = 0; id < top; id++) {
      final got = _w.spawn();
      assert(got == id);
      final s = saved[id];
      if (s == null) continue;
      t.add(id);
      for (var p = 0; p < _pools; p++) {
        _w.resizePool(p, id, lengths[id]);
      }
      t
        ..setCount(id, counts[id])
        ..setStepped(id, stepped[id]);
      final o = t.lifeOffset(id);
      for (final (i, (data, k)) in _columns(t).indexed) {
        switch (data) {
          case final Float32List l:
            l.setAll(o * k, s[i] as Float32List);
          case final Float64List l:
            l.setAll(o * k, s[i] as Float64List);
          case final Int32List l:
            l.setAll(o * k, s[i] as Int32List);
          case final Uint8List l:
            l.setAll(o * k, s[i] as Uint8List);
        }
      }
    }
    for (var id = 0; id < top; id++) {
      if (saved[id] == null) _w.despawn(id);
    }
  }

  // alloc-cold: a store made again
  static List<(Object, int)> _columns(ParticlesTable t) => [
    (t.positionData, 3),
    (t.velocityData, 3),
    (t.colorData, 4),
    (t.sizeData, 2),
    (t.maxSizeData, 1),
    (t.lifeData, 1),
    (t.ageData, 1),
    (t.rotationData, 1),
    (t.rotationSpeedData, 1),
    (t.frameRateData, 1),
    (t.animationData, 1),
    (t.frameStartData, 1),
    (t.frameCountData, 1),
    (t.holdData, 1),
    (t.freshData, 1),
  ];

  /// Closes the store.
  Future<void> close() async {
    _finalizer.detach(this);
    _memory.writer = null;
    await _settled(_starting);
    await _w.close();
    curves.close();
  }
}

/// The native memory of an [EmitterStore].
final class _StoreMemory {
  FrameWriter? writer;
  CurveTable? curves;

  void free() {
    final w = writer;
    if (w != null) unawaited(w.close());
    curves?.close();
  }
}

/// The bucket simulation of each emitter whose update ran in this frame,
/// over its records, with the values that [EmitterStore] wrote into its
/// step, local and kill columns.
final class _BucketStep extends ChunkSystem {
  // alloc-cold: once per store or pool
  _BucketStep(this.t)
    : super(
        'S1 bucket step',
        Query(t.particles.store, all: [t.particles]),
        writes: [t.particles],
        parallelRows: 2,
      );

  final S1particlesTables t;
  final _v = Float64List(ParticlesTable.stepStride);

  /// The scratch of the acceleration's step and of a velocity's step, in
  /// float32 as the vectors that they stand for.
  final _f = Float32List(6);

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    final v = _v;
    for (var r = from; r < to; r++) {
      if (p.steppedAt(r) == 0) continue;
      final n = p.countAt(r);
      for (var k = 0; k < ParticlesTable.stepStride; k++) {
        v[k] = p.stepAt(r, k);
      }
      final left = _records(p.lifeOffsetAt(r), n, p.localAt(r), p.killAt(r));
      if (left != n) p.setCountAt(r, left);
    }
  }

  /// Steps the records of emitter [id] alone.
  void runOne(int id) {
    final p = t.particles, v = _v, n = p.count(id);
    for (var k = 0; k < ParticlesTable.stepStride; k++) {
      v[k] = p.step(id, k);
    }
    final left = _records(p.lifeOffset(id), n, p.local(id), p.kill(id));
    if (left != n) p.setCount(id, left);
  }

  /// Steps the [n] records from record [o0]. Returns the records left.
  int _records(int o0, int n, int local, int kill) {
    final p = t.particles, v = _v, sc = _f;
    final s = v[0] * v[1];
    final dragK = v[4];
    // The acceleration times s, rounded as the vector's scale rounded it.
    sc
      ..[0] = v[5]
      ..[1] = v[6]
      ..[2] = v[7];
    sc
      ..[0] = sc[0] * s
      ..[1] = sc[1] * s
      ..[2] = sc[2] * s;
    final age = p.ageData, life = p.lifeData;
    final pos = p.positionData, vel = p.velocityData;
    final maxSizes = p.maxSizeData, rot = p.rotationData;
    final rotSpeed = p.rotationSpeedData;
    // Every live particle, this frame's new ones too: the bucket simulation
    // runs after the emitter update and before the fill, so a particle is
    // drawn one step older than AddParticles left it
    // [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1].
    for (var j = 0; j < n;) {
      final i = o0 + j;
      age[i] += s * v[2];
      if (kill != 0) age[i] = life[i];
      if (age[i] >= life[i]) {
        _removeSwap(o0, j, n);
        n--;
        continue;
      }
      final o = i * 3;
      if (local == 0) {
        pos[o] = pos[o] + v[8];
        pos[o + 1] = pos[o + 1] + v[9];
        pos[o + 2] = pos[o + 2] + v[10];
      }
      // Vector3's setFrom, scale and add: each product rounds to a float32
      // in the scratch before the sum.
      final k = s * v[3];
      sc
        ..[3] = vel[o] * k
        ..[4] = vel[o + 1] * k
        ..[5] = vel[o + 2] * k;
      pos[o] = pos[o] + sc[3];
      pos[o + 1] = pos[o + 1] + sc[4];
      pos[o + 2] = pos[o + 2] + sc[5];
      vel[o] = vel[o] + sc[0];
      vel[o + 1] = vel[o + 1] + sc[1];
      vel[o + 2] = vel[o + 2] + sc[2];
      final maxSize = maxSizes[i];
      if (dragK != 0 && maxSize > 0) {
        final d = -(dragK / maxSize) * s;
        sc
          ..[3] = vel[o] * d
          ..[4] = vel[o + 1] * d
          ..[5] = vel[o + 2] * d;
        vel[o] = vel[o] + sc[3];
        vel[o + 1] = vel[o + 1] + sc[4];
        vel[o + 2] = vel[o + 2] + sc[5];
      }
      rot[i] += rotSpeed[i] * s;
      j++;
    }
    return n;
  }

  /// Puts the last of the [n] records from [o0] in the place of record [j].
  void _removeSwap(int o0, int j, int n) {
    final last = n - 1;
    if (j == last) return;
    final p = t.particles, a = o0 + j, b = o0 + last;
    _copy(p.positionData, a, b, 3);
    _copy(p.velocityData, a, b, 3);
    _copy(p.colorData, a, b, 4);
    _copy(p.sizeData, a, b, 2);
    p.maxSizeData[a] = p.maxSizeData[b];
    p.lifeData[a] = p.lifeData[b];
    p.ageData[a] = p.ageData[b];
    p.rotationData[a] = p.rotationData[b];
    p.rotationSpeedData[a] = p.rotationSpeedData[b];
    p.frameRateData[a] = p.frameRateData[b];
    p.animationData[a] = p.animationData[b];
    p.frameStartData[a] = p.frameStartData[b];
    p.frameCountData[a] = p.frameCountData[b];
    p.holdData[a] = p.holdData[b];
    p.freshData[a] = p.freshData[b];
  }

  static void _copy(Float32List l, int a, int b, int k) {
    for (var c = 0; c < k; c++) {
      l[a * k + c] = l[b * k + c];
    }
  }
}

/// The systems of an [EmitterStore]'s pool over [store], on its isolate and
/// on each worker.
List<ChunkSystem> emitterSystems(FrameStore store, Object? context) {
  final t = S1particlesTables(store);
  return [
    _BucketStep(t),
    _FillStep(t, CurveReader(AssetTable.attach(context! as AssetDescriptor))),
  ];
}
