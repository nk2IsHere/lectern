import 'dart:math' as math;

import 'package:mcsm_look/src/render/ecs/caster_store.dart';
import 'package:test/test.dart';

/// The reach of each caster to each light as the store's system writes it,
/// against the sphere test made in place, over frames that move casters and
/// lights.
void main() {
  bool direct(List<double> c, int cg, List<double> l, int lg) {
    if (cg & lg == 0) return false;
    final dx = c[0] - l[0], dy = c[1] - l[1], dz = c[2] - l[2];
    final r = c[3] + l[3];
    return dx * dx + dy * dy + dz * dz <= r * r;
  }

  Future<void> frames() async {
    final store = CasterStore(capacity: 64);
    final rnd = math.Random(7);
    List<double> sphere() => [
      for (var k = 0; k < 3; k++) rnd.nextDouble() * 20 - 10,
      rnd.nextDouble() * 3,
    ];
    final casters = [for (var i = 0; i < 300; i++) sphere()];
    final groups = [for (var i = 0; i < 300; i++) 1 + rnd.nextInt(7)];
    final lights = [for (var j = 0; j < 40; j++) sphere()];
    final lightGroups = [for (var j = 0; j < 40; j++) 1 << rnd.nextInt(3)];
    final ids = <int>[];
    final before = <List<bool>>[];
    for (var frame = 0; frame < 20; frame++) {
      store.beginFrame();
      if (frame == 0) {
        for (var i = 0; i < casters.length; i++) {
          final id = store.spawn();
          if (id < 0) {
            store.grow();
            ids.clear();
            frame = -1;
            break;
          }
          ids.add(id);
        }
        if (frame < 0) continue;
      }
      for (var i = 0; i < casters.length; i++) {
        if (frame > 0 && rnd.nextInt(5) != 0) continue;
        if (frame > 0) casters[i] = sphere();
        final c = casters[i];
        store.setCaster(ids[i], c[0], c[1], c[2], c[3], groups[i]);
      }
      if (frame == 7) lights[3] = sphere();
      final slots = <int>[];
      for (var j = 0; j < lights.length; j++) {
        final l = lights[j];
        slots.add(
          store.setLight('l$j', l[0], l[1], l[2], l[3], lightGroups[j]),
        );
      }
      store.run();
      final now = <List<bool>>[];
      for (var i = 0; i < casters.length; i++) {
        final row = <bool>[];
        for (var j = 0; j < lights.length; j++) {
          final want = direct(casters[i], groups[i], lights[j], lightGroups[j]);
          expect(
            store.reaches(ids[i], slots[j]),
            want,
            reason: 'caster $i, light $j, frame $frame',
          );
          if (frame > 0) {
            expect(
              store.flipped(ids[i], slots[j]),
              before[i][j] != want,
              reason: 'the flip of caster $i, light $j, frame $frame',
            );
          }
          row.add(want);
        }
        now.add(row);
      }
      before
        ..clear()
        ..addAll(now);
      // The pool starts between frames.
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (CasterStore.workers > 0) expect(store.workerStages, greaterThan(0));
  }

  // MCSM_BUILD_WORKERS sets the pool's workers, which run the reach from
  // the frame after the pool started.
  test('the reach of a store that grows, over 20 frames', frames);

  // Each store grows before its pool has started.
  test('the reach of a store that grows, on 2 workers', () async {
    final workers = CasterStore.workers;
    CasterStore.workers = 2;
    try {
      await frames();
    } finally {
      CasterStore.workers = workers;
    }
  });
}
