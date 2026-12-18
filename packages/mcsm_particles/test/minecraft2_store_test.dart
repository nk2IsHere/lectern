import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mcsm_particles/minecraft2.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

EmitterKeys _keys(Map<String, Object?> m) => EmitterKeys((k) => m[k]);

/// Buckets of emitters with their own life, acceleration and drag, one of
/// them over a floor that the particles hit, stepped for [frames] frames in
/// [store]. Returns each bucket's records and each emitter's live count.
Future<List<Object>> _run(ParticleStore store, int frames) async {
  await store.ready();
  final floor = ParticleGroup()
    ..planes.add(CollisionPlane(Vector3(0, -1, 0), -0.5, 0.3, 0.2));
  final emitters = <Emitter>[];
  final buckets = <Bucket>[];
  for (var i = 0; i < 6; i++) {
    final e = Emitter(
      _keys({
        'Emitter - Max Particles': 400 + 100 * i,
        'Emitter - Spawn Rate': 600.0 + 50 * i,
        'Emitter - PP Lifespan Min': 0.5 + 0.1 * i,
        'Emitter - PP Lifespan Max': 1.5 + 0.1 * i,
        'Emitter - Spawn Volume Size': [2.0, 2.0, 2.0],
        'Emitter - Global Acceleration': [0.0, -9.8 + i, 0.0],
        'Emitter - Global Drag': 0.1 * i,
        'Emitter - PP Speed Min': 1.0,
        'Emitter - PP Speed Max': 3.0 + i,
      }),
      null,
      null,
      clockSeed: 11 + 2 * i,
      store: store,
    );
    if (i.isOdd) e.group = floor;
    if (i == 4) e.visible = false;
    emitters.add(e);
    buckets.add(Bucket(store, 'b$i', localSpace: i == 2));
  }
  final world = Matrix4.identity();
  for (var f = 0; f < frames; f++) {
    world.setTranslationRaw(0.01 * f, 0, 0);
    for (var i = 0; i < emitters.length; i++) {
      emitters[i].update(1 / 30, world);
      buckets[i].add(emitters[i]);
    }
    if (f == frames ~/ 2) emitters[3].killPending = true;
    store.simulate(1 / 30);
    // A store made again starts its pool in the meantime.
    await store.ready();
  }
  // Each bucket filled in the store's fill stage, into native memory.
  store.writeLooks();
  final views = [Vector3(0.5, 1, -8), Vector3(0, 0, 1)];
  final layouts = [
    for (var i = 0; i < buckets.length; i++) fillLayouts[i * 3 % 16],
  ];
  final blocks = <Pointer<Uint8>>[];
  for (var i = 0; i < buckets.length; i++) {
    final b = buckets[i];
    final p = malloc<Uint8>(b.count * 4 * layouts[i].stride + 1);
    blocks.add(p);
    store.wantFill(
      b.id,
      layouts[i],
      views[0].storage,
      views[1].storage,
      0,
      i == 3 ? 2.0 : 1.0,
      p.address,
    );
  }
  store.fill();
  final fills = <Uint8List>[];
  for (var i = 0; i < buckets.length; i++) {
    final n = store.drawn(buckets[i].id);
    fills.add(
      Uint8List.fromList(blocks[i].asTypedList(n * 4 * layouts[i].stride)),
    );
    malloc.free(blocks[i]);
  }
  return [
    ...fills,
    for (final b in buckets) ...[
      Float32List.fromList(
        store.f.sublist(store.fAt(b.id), store.fAt(b.id) + b.count * fWords),
      ),
      Float64List.fromList(
        store.d.sublist(store.dAt(b.id), store.dAt(b.id) + b.count * dWords),
      ),
    ],
    [for (final e in emitters) e.live],
  ];
}

void main() {
  test('the workers step and fill the buckets to the same records and '
      'vertices', () async {
    final workers = ParticleWorkers.workers;
    final least = ParticleWorkers.parallelParticles;
    // Small pools make the store again during the frames.
    final local = ParticleStore(capacity: 4, records: 64);
    ParticleWorkers.workers = 2;
    ParticleWorkers.parallelParticles = 0;
    final pooled = ParticleStore(capacity: 4, records: 64);
    ParticleWorkers.workers = workers;
    ParticleWorkers.parallelParticles = least;
    try {
      final want = await _run(local, 40);
      final got = await _run(pooled, 40);
      expect(pooled.pooledSteps, greaterThan(20));
      expect(pooled.stores, greaterThan(1));
      expect(got, want);
      // The fills drew particles, the hidden emitter's none.
      expect((want[0] as Uint8List).length, greaterThan(0));
      expect((want[4] as Uint8List).length, 0);
      expect((want.last as List<int>).any((n) => n > 0), isTrue);
    } finally {
      await local.close();
      await pooled.close();
    }
  });
}
