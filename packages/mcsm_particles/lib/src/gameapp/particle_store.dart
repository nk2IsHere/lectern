part of 'emitter.dart';

/// GameApp.exe's live particles in a store of their own (`particles.yaml`).
/// Each emitter has one entity whose records are the particles of its
/// bucket, one pool per field. Only this isolate writes the store and no
/// reader attaches. It keeps the slot of its first frame bound for its
/// life.
final class S1ParticleStore {
  // alloc-cold: once per session's particles or test
  S1ParticleStore({int capacity = 64, int records = 4096}) {
    _finalizer.attach(this, _memory, detach: this);
    _make(capacity, records);
  }

  /// The store of the emitters that are made without one.
  static final shared = S1ParticleStore();

  late FrameWriter _w;
  late S1particlesTables tables;
  late _BucketStep _step;
  late Schedule _schedule;
  int _capacity = 0, _records = 0;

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
    _step = _BucketStep(tables, emitters);
    _schedule = Schedule(_w, [_step]);
    _memory.writer = _w;
    _capacity = capacity;
    _records = records;
    moves++;
    stores++;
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
  /// in this frame for [dt] seconds, and clears their marks.
  void simulate(double dt) {
    _step.dt = dt;
    _schedule.run();
  }

  /// Makes the store again with room for [capacity] entities and [records]
  /// records per pool. Each entity keeps its id and its records.
  // alloc-cold: a store whose entities or pools are full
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
    final old = _w;
    _memory.writer = null;
    unawaited(old.close());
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
    await _w.close();
  }
}

/// The native memory of an [S1ParticleStore].
final class _StoreMemory {
  FrameWriter? writer;

  void free() {
    final w = writer;
    if (w != null) unawaited(w.close());
  }
}

/// The bucket simulation of each emitter whose update ran in this frame,
/// over its records. It reads the emitters' values through [emitters] and
/// runs on the store's isolate.
final class _BucketStep extends ChunkSystem {
  // alloc-cold: once per store
  _BucketStep(this.t, this.emitters)
    : super(
        'S1 bucket step',
        Query(t.particles.store, all: [t.particles]),
        writes: [t.particles],
      );

  final S1particlesTables t;
  final List<ParticleEmitter?> emitters;
  double dt = 0;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    for (var r = from; r < to; r++) {
      if (p.steppedAt(r) == 0) continue;
      p.setSteppedAt(r, 0);
      emitters[p.idAt(r)]!._simulate(dt);
    }
  }
}
