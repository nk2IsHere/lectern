import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mcsm_particles/gameapp.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

// The treehouse torches' values, over the module defaults.
const _fire = <String, Object?>{
  'Emitter - Enabled': true,
  'Emitter - Max Particles': 4,
  'Emitter - Geometry Rotation': 90.0,
  'Emitter - Global Speed Weight': 0.0,
  'Emitter - PP Lifespan Max': 2.0,
  'Emitter - PP Lifespan Min': 0.8,
  'Emitter - PP Scale Max': 0.17,
  'Emitter - PP Scale Min': 0.15,
  'Emitter - PP Speed Max': 1.0,
  'Emitter - PP Speed Min': 1.0,
  'Emitter - Spawn Volume Offset': [0.0, 0.0, -0.05],
  'Emitter - Spawn Volume Size': [0.0, 0.01, 0.0],
  'Emitter - Sort Mode': {'mVal': 3},
  'Emitter - Geometry Type': {'mVal': 3},
};

const _smoke = <String, Object?>{
  'Emitter - Enabled': true,
  'Emitter - Max Particles': 3,
  'Emitter - Global Drag': -0.1,
  'Emitter - PP Lifespan Max': 1.5,
  'Emitter - PP Lifespan Min': 0.2,
  'Emitter - PP Scale Max': 0.17,
  'Emitter - PP Scale Min': 0.1,
  'Emitter - PP Speed Max': 0.8,
  'Emitter - PP Speed Min': 0.2,
  'Emitter - Spawn Rate': 5.0,
  'Emitter - Sprite Animation Cycles': 1.0,
  'Emitter - Sprite Animation Rate': 1.0,
  'Emitter - Spawn Extent Max': [0.075, 0.075, 0.075],
  'Emitter - Spawn Extent Min': [-0.075, -0.075, -0.075],
  'Emitter - Alpha Mode': {'mVal': 1},
  'Emitter - Sort Mode': {'mVal': 4},
  'Emitter - PP Color Type': {'mVal': 2},
  'Emitter - PP Color': [
    [0.137, 0.137, 0.137, 1.0],
    [0.431, 0.431, 0.431, 1.0],
  ],
};

EmitterParams _params(Map<String, Object?> m) =>
    EmitterParams.read((k) => m[k]);

/// One animation of [n] rows: offset 0, corner (s,0,0,s), colour 1, with
/// the scale falling linearly from 1 to [end].
ParticleCurves _curves({int n = 1, double end = 1}) => ParticleCurves([
  for (var a = 0; a < n; a++)
    CurveAnimation('a$a', () {
      final f = Float32List(1024 * 12);
      for (var k = 0; k < 1024; k++) {
        final s = 1 + (end - 1) * k / 1023;
        f
          ..[k * 12 + 4] = s
          ..[k * 12 + 7] = s
          ..[k * 12 + 8] = 1
          ..[k * 12 + 9] = 1
          ..[k * 12 + 10] = 1
          ..[k * 12 + 11] = 1;
      }
      return f;
    }()),
]);

const _flame = SpriteDef(
  texture: 'fx_mcFlameTorch',
  columns: 1,
  rows: 1,
  size: (1, 1),
  blendMode: 1,
  animations: [SpriteAnimation('4da51cb93be70ba1', 0, 1)],
);

const _smokeSprite = SpriteDef(
  texture: 'fx_mcSmoke',
  columns: 8,
  rows: 1,
  size: (1, 1),
  blendMode: 1,
  animations: [SpriteAnimation('4da51cb93be70ba1', 0, 8)],
);

/// The fire emitter's world: rotation (−0.7071,0,0,0.7071) turns local +Z
/// to world up.
Matrix4 _torchWorld() => Matrix4.compose(
  Vector3(1, 18, 2),
  Quaternion(-math.sqrt1_2, 0, 0, math.sqrt1_2),
  Vector3.all(1),
);

ParticleEmitter _emitter(Map<String, Object?> m, SpriteDef sprite) =>
    ParticleEmitter(_params(m), _curves(n: 2), sprite, seed: 7);

void _run(ParticleEmitter e, double seconds, {double dt = 1 / 60}) {
  final n = (seconds / dt).round();
  for (var i = 0; i < n; i++) {
    e.update(dt, _torchWorld());
    e.simulate(dt);
  }
}

void main() {
  test('the store steps every updated emitter when it is made again during '
      'the updates', () {
    // Two bursts of 3,000 particles in a store with room for fewer. The
    // spawns make the store again in the middle of the frame's updates.
    final small = EmitterStore(capacity: 2, records: 16);
    final large = EmitterStore(records: 1 << 16);
    final burst = <String, Object?>{
      ..._fire,
      'Emitter - Max Particles': 3000,
      'Emitter - Spawn Burst Duration': 0.0,
    };
    List<double> ages(EmitterStore store) {
      final es = [
        for (var i = 0; i < 2; i++)
          ParticleEmitter(
            _params(burst),
            _curves(n: 2),
            _flame,
            seed: 7 + i,
            store: store,
          ),
      ];
      for (var f = 0; f < 3; f++) {
        for (final e in es) {
          e.update(1 / 60, _torchWorld());
        }
        store.simulate(1 / 60);
      }
      return [
        for (final e in es)
          for (final q in e.particles) q.age,
      ];
    }

    final a = ages(small), b = ages(large);
    expect(a, hasLength(6000));
    expect(small.stores, greaterThan(1));
    expect(large.stores, 1);
    expect(a, b);
  });

  test(
    'the workers step and fill the emitters to the same particles and quads',
    () async {
      final workers = ParticleWorkers.workers;
      final least = ParticleWorkers.parallelParticles;
      final local = EmitterStore(capacity: 2, records: 16);
      ParticleWorkers.workers = 2;
      ParticleWorkers.parallelParticles = 0;
      final pooled = EmitterStore(capacity: 2, records: 16);
      ParticleWorkers.workers = workers;
      ParticleWorkers.parallelParticles = least;
      Future<List<Object>> run(EmitterStore store) async {
        await store.ready();
        final es = [
          for (var i = 0; i < 4; i++)
            ParticleEmitter(
              _params({
                ..._fire,
                'Emitter - Max Particles': 300,
                'Emitter - Global Speed Weight': 1.0,
                'Emitter - Global Acceleration': [0.0, -2.0 + i, 0.5],
                'Emitter - Global Drag': 0.25 * i,
                'Emitter - Local Space': i == 1,
                'Emitter - Geometry Type': i == 2 ? 3 : 1,
                'Emitter - PP Scale By Speed': 0.5,
              }),
              _curves(n: 2),
              _flame,
              seed: 3 + i,
              store: store,
            ),
        ];
        for (var f = 0; f < 40; f++) {
          for (final e in es) {
            e.update(1 / 60, _torchWorld());
          }
          store.simulate(1 / 60);
          await store.ready();
        }
        // Each emitter filled in the store's fill stage into native memory,
        // and on the isolate into its own quads.
        final cam = ParticleCamera(
          position: Vector3(0.2, 0.5, -3),
          forward: Vector3(0, 0, 1),
          right: Vector3(1, 0, 0),
          up: Vector3(0, 1, 0),
        );
        final blocks = <Pointer<Float>>[];
        for (final e in es) {
          final p = malloc<Float>(e.particleCount * 108 + 1);
          blocks.add(p);
          store.wantFill(e, cam, p.address);
        }
        store.fill();
        final fills = <Object>[];
        for (var i = 0; i < es.length; i++) {
          final n = store.drawn(es[i].id);
          final staged = Float32List.fromList(blocks[i].asTypedList(n * 108));
          malloc.free(blocks[i]);
          final q = es[i].fill(cam);
          expect(staged, Float32List.sublistView(q.vertices, 0, q.count * 108));
          fills.add(staged);
        }
        expect((fills[0] as Float32List).length, greaterThan(0));
        return [
          ...fills,
          for (final e in es)
            for (final q in e.particles) ...[
              q.position.x,
              q.position.y,
              q.position.z,
              q.velocity.x,
              q.velocity.y,
              q.age,
              q.rotation,
            ],
        ];
      }

      try {
        final want = await run(local), got = await run(pooled);
        expect(want, isNotEmpty);
        expect(pooled.pooledSteps, greaterThan(20));
        expect(pooled.stores, greaterThan(1));
        expect(got, want);
      } finally {
        await local.close();
        await pooled.close();
      }
    },
  );

  group('rate and pool', () {
    test('automatic: Max/LifeMax per second, pool Max', () {
      final p = _params(_fire);
      expect(p.spawnRate, closeTo(2, 1e-9));
      expect(p.pool, 4);
    });

    test('explicit rate ignores Max: pool trunc(LifeMax·rate)', () {
      final p = _params(_smoke);
      expect(p.spawnRate, closeTo(5, 1e-9));
      expect(p.pool, 7);
    });

    test('no rate and no Max: no spawning', () {
      final p = _params({..._fire, 'Emitter - Max Particles': 0});
      expect(p.spawnRate, 0);
    });
  });

  test('fire births every 0.5 s once the phase is in (footage shot A)', () {
    final e = _emitter(_fire, _flame);
    final births = <double>[];
    var seen = 0;
    const dt = 1 / 60;
    for (var i = 0; i < 6 * 60; i++) {
      e.update(dt, _torchWorld());
      e.simulate(dt);
      if (e.spawned > seen) {
        seen = e.spawned;
        births.add((i + 1) * dt);
      }
    }
    expect(births.length, greaterThanOrEqualTo(11));
    for (var k = 1; k < births.length; k++) {
      expect(births[k] - births[k - 1], closeTo(0.5, dt + 1e-9));
    }
  });

  test('Speed Weight 0: flames stay put after the pre-advance', () {
    final e = _emitter(_fire, _flame);
    _run(e, 1);
    final p = e.particles.first;
    final y0 = p.position.y;
    _run(e, 0.2);
    // The particles are copies: the first one read again.
    expect(e.particles.first.position.y, y0);
    // Spawned 5 cm below the emitter (local −Z is world down) plus the
    // AddParticles vel·age0 term (≤ one frame at 1 m/s).
    expect(y0, inInclusiveRange(18 - 0.05, 18 - 0.05 + 1 / 60 + 1e-6));
    // Velocity along local +Z = world up, used for the streak axis only.
    expect(p.velocity.x, closeTo(0, 1e-6));
    expect(p.velocity.y, closeTo(1, 1e-6));
  });

  test('negative drag accelerates the smoke: v·exp(0.1·t/size)', () {
    final e = _emitter(_smoke, _smokeSprite);
    _run(e, 0.1, dt: 1 / 600);
    final p = e.particles.first;
    final v0 = p.velocity.length;
    final size = p.maxSize;
    _run(e, 0.05, dt: 1 / 600);
    final expected = v0 * math.exp(0.1 * 0.05 / size);
    final q = e.particles.first;
    expect(q.maxSize, size);
    expect(q.velocity.length, closeTo(expected, expected * 1e-3));
  });

  test('a disabled emitter stops spawning; its particles live on', () {
    final e = _emitter(_fire, _flame);
    _run(e, 1);
    final n = e.spawned;
    // Those that don't reach their life on this step live on.
    final live = e.particles.where((q) => q.age + 1 / 60 < q.life).length;
    expect(live, greaterThan(0));
    e.update(1 / 60, _torchWorld(), enabled: false);
    e.simulate(1 / 60);
    expect(e.spawned, n);
    expect(e.particles.length, live);
  });

  test('a burst particle draws from the second frame after its spawn, '
      'three steps old', () {
    // fx_camFlashHitCube: spawned by the update of its enable frame (age 0),
    // simulated in it and each frame after, first shown two frames later
    // [ORACLE ep104 cs_jesseKillsWitherStorm_1].
    final e = _emitter({
      ..._fire,
      'Emitter - Spawn Burst Duration': 0.0,
      'Emitter - Spawn Randomize Initial': false,
    }, _flame);
    final cam = ParticleCamera(
      position: Vector3(0, 18, 3),
      forward: Vector3(0, 0, -1),
      right: Vector3(1, 0, 0),
      up: Vector3(0, 1, 0),
    );
    e.update(1 / 30, _torchWorld());
    expect(e.particles, isNotEmpty);
    final age0 = e.particles.first.age;
    e.simulate(1 / 30);
    expect(e.fill(cam).count, 0);
    e.update(1 / 30, _torchWorld(), enabled: false);
    e.simulate(1 / 30);
    expect(e.fill(cam).count, 0);
    e.update(1 / 30, _torchWorld(), enabled: false);
    e.simulate(1 / 30);
    expect(e.fill(cam).count, e.particles.length);
    expect(e.particles.first.age, closeTo(age0 + 3 / 30, 1e-9));
  });

  test('a rate-spawned particle draws in its spawn frame one step older than '
      'its pre-advanced age', () {
    // fx_actorBurn_fire (automatic rate, Pre Roll): added at age 0 by the
    // update of its enable frame and filled in that frame at 0.0333
    // [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1].
    final e = _emitter({
      ..._fire,
      'Emitter - Spawn Randomize Initial': false,
      'Emitter - Pre Roll': true,
    }, _flame);
    final cam = ParticleCamera(
      position: Vector3(0, 18, 3),
      forward: Vector3(0, 0, -1),
      right: Vector3(1, 0, 0),
      up: Vector3(0, 1, 0),
    );
    e.update(1 / 30, _torchWorld());
    expect(e.particles, isNotEmpty);
    final ages = [for (final q in e.particles) q.age];
    e.simulate(1 / 30);
    // Simulated in its spawn frame too, after AddParticles' pre-advance.
    expect(
      [for (final q in e.particles) q.age],
      [for (final a in ages) closeTo(a + 1 / 30, 1e-9)],
    );
    expect(e.fill(cam).count, e.particles.length);
  });

  test('Kill Particles on disable empties the bucket next step', () {
    final e = _emitter({
      ..._fire,
      'Emitter - Kill Particles on disable': true,
    }, _flame);
    _run(e, 1);
    e.update(1 / 60, _torchWorld(), enabled: false);
    e.simulate(1 / 60);
    expect(e.particles, isEmpty);
  });

  test('particles die at their life (swap-remove)', () {
    final e = _emitter(_fire, _flame);
    _run(e, 10);
    for (final p in e.particles) {
      expect(p.age, lessThan(p.life));
      expect(p.life, inInclusiveRange(0.8, 2.0));
    }
    expect(e.particles.length, lessThanOrEqualTo(4));
  });

  test('no live-count cap: pulsed bursts spawn every pulse', () {
    // fx_blockBreakEmitter's shape: Max 2 over a 0.02 s burst, Enabled one
    // frame in three (the exe's spawn loop never compares the live count
    // with Max).
    final e = _emitter({
      ..._fire,
      'Emitter - Max Particles': 2,
      'Emitter - Spawn Burst Duration': 0.02,
      'Emitter - PP Lifespan Min': 1.0,
      'Emitter - PP Lifespan Max': 1.0,
    }, _flame);
    const dt = 1 / 30;
    var pulses = 0, most = 0;
    for (var i = 0; i < 30; i++) {
      final on = i % 3 == 0;
      if (on) pulses++;
      e.update(dt, _torchWorld(), enabled: on);
      e.simulate(dt);
      most = math.max(most, e.particles.length);
    }
    expect(e.spawned, 2 * pulses);
    expect(most, greaterThan(2));
  });

  test('random-lerp colour stays between the set and is stored as is', () {
    final e = _emitter(_smoke, _smokeSprite);
    _run(e, 2);
    for (final p in e.particles) {
      expect(p.color.x, inInclusiveRange(0.137, 0.431));
      expect(p.color.x, p.color.y);
    }
  });

  group('spawn shapes', () {
    // fx_rainEmitter's volume (templeHubNight): a cylinder 20 × 20 × 2.
    const rain = <String, Object?>{
      'Emitter - Enabled': true,
      'Emitter - Max Particles': 30,
      'Emitter - PP Lifespan Max': 1.0,
      'Emitter - PP Lifespan Min': 1.0,
      'Emitter - Spawn Volume Size': [20.0, 20.0, 2.0],
      'Emitter - Spawn Shape': {'mVal': 3},
    };

    List<Vector3> spawnAt(Map<String, Object?> m) {
      final e = ParticleEmitter(_params(m), null, null, seed: 3);
      for (var i = 0; i < 600; i++) {
        e.update(1 / 60, Matrix4.identity());
        e.simulate(1 / 60);
      }
      return [for (final q in e.particles) q.position];
    }

    test('a cylinder spans the whole size around local Z (no × 0.5), '
        'height in [−size.z, size.z]', () {
      final ps = spawnAt(rain);
      expect(ps.length, greaterThan(20));
      var outside = 0;
      for (final p in ps) {
        final r = math.sqrt(p.x * p.x + p.y * p.y);
        expect(r, lessThanOrEqualTo(20 + 1e-4));
        expect(p.z.abs(), lessThanOrEqualTo(2 + 1e-4));
        if (r > 10) outside++;
      }
      // The radius is linear in [0, 1) (not area-uniform): half beyond 10.
      expect(outside, greaterThan(ps.length ~/ 4));
    });

    test('a sphere puts points within the size along each axis', () {
      final ps = spawnAt({
        ...rain,
        'Emitter - Spawn Shape': {'mVal': 2},
      });
      for (final p in ps) {
        final n = Vector3(p.x / 20, p.y / 20, p.z / 2);
        expect(n.length, lessThanOrEqualTo(1 + 1e-4));
      }
    });

    test('a box spans half the size', () {
      final ps = spawnAt({
        ...rain,
        'Emitter - Spawn Shape': {'mVal': 1},
      });
      for (final p in ps) {
        expect(p.x.abs(), lessThanOrEqualTo(10 + 1e-4));
        expect(p.z.abs(), lessThanOrEqualTo(1 + 1e-4));
      }
    });
  });

  group('fill', () {
    // Camera 3 m in front of the torch along world −Z, looking at it.
    final cam = ParticleCamera(
      position: Vector3(1, 18, -1),
      forward: Vector3(0, 0, 1),
      right: Vector3(1, 0, 0),
      up: Vector3(0, 1, 0),
    );

    test('YoungestFirst draws the oldest last (on top)', () {
      final e = _emitter(_fire, _flame);
      _run(e, 3);
      final q = e.fill(cam);
      expect(q.count, greaterThan(1));
      for (var i = 1; i < q.count; i++) {
        expect(q.ages[i], greaterThanOrEqualTo(q.ages[i - 1]));
      }
    });

    test('a streak along world up is an upright quad, side 2·scale', () {
      final e = _emitter(_fire, _flame);
      _run(e, 0.6);
      // Quad 0 is the youngest (drawn first).
      final p = e.particles.reduce((a, b) => a.age <= b.age ? a : b);
      final q = e.fill(cam);
      final v = q.positions;
      // Six vertices per quad: (−,−) (+,−) (+,+), (−,−) (+,+) (−,+) in
      // (cx, cy); cy runs along the velocity (rotation 90°), cx across it.
      double x(int i) => v[i * 3];
      double y(int i) => v[i * 3 + 1];
      final height = y(2) - y(0);
      final width = (x(1) - x(0)).abs();
      // _curves(end: 1): the corner matrix is (1,0,0,1) throughout.
      expect(height, closeTo(2 * p.size.x, 1e-5));
      expect(width, closeTo(2 * p.size.y, 1e-5));
      // Texture top (v = 0) at the velocity end.
      expect(q.uvs[2 * 2 + 1], closeTo(0, 1e-9));
      expect(q.uvs[0 * 2 + 1], closeTo(1, 1e-9));
    });

    test('a sprite pivot moves the corners: the quad stays a square, '
        'shifted by pivot half-sizes in its rotated frame (vs 3586 on v4)', () {
      // Ep106's fx_fireflies: Pivot X 5, scale 0.02; turned 30°.
      final e = ParticleEmitter(
        _params({
          ..._smoke,
          'Emitter - PP Color Type': {'mVal': 1},
          'Emitter - PP Scale Max': 0.02,
          'Emitter - PP Scale Min': 0.02,
          'Emitter - PP Rotation Max': 30.0,
          'Emitter - PP Rotation Min': 30.0,
          'Emitter - Geometry Pivot X': 5.0,
        }),
        _curves(),
        _smokeSprite,
        seed: 7,
      );
      _run(e, 1);
      final q = e.fill(cam);
      expect(q.count, greaterThan(0));
      final v = q.positions;
      const s = 0.02;
      final c = math.cos(math.pi / 6), sn = math.sin(math.pi / 6);
      for (var k = 0; k < q.count; k++) {
        // Vertices 0, 1, 2, 5 are the corners (−,−) (+,−) (+,+) (−,+).
        Vector2 at(int i) =>
            Vector2(v[(k * 6 + i) * 3], v[(k * 6 + i) * 3 + 1]);
        final a = at(0), b = at(1), cc = at(2), d = at(5);
        // A square of side 2·scale: the old rule (pivot after the turn)
        // folded it into a triangle-like shape.
        expect(a.distanceTo(b), closeTo(2 * s, 1e-5));
        expect(b.distanceTo(cc), closeTo(2 * s, 1e-5));
        expect(cc.distanceTo(d), closeTo(2 * s, 1e-5));
        expect(a.distanceTo(cc), closeTo(d.distanceTo(b), 1e-5));
        // Its centre 5 half-sizes from its particle, along the turned x.
        final centre = (a + cc)..scale(0.5);
        expect(
          e.particles.any(
            (p) =>
                (p.position.x + 5 * s * c - centre.x).abs() < 1e-5 &&
                (p.position.y - 5 * s * sn - centre.y).abs() < 1e-5,
          ),
          isTrue,
        );
      }
    });

    test('the smoke strip steps through its 8 frames once per life', () {
      final e = _emitter(_smoke, _smokeSprite);
      _run(e, 1);
      final q = e.fill(cam);
      for (var i = 0; i < q.count; i++) {
        final f = q.frames[i];
        final p = q.ages[i] / q.lives[i];
        expect(f, (p * 8).floor().clamp(0, 7));
      }
    });

    test('near fade hides particles under Fade Near End', () {
      final e = _emitter(_fire, _flame);
      _run(e, 2);
      final close = ParticleCamera(
        position: Vector3(1, 17.95, 1.7),
        forward: Vector3(0, 0, 1),
        right: Vector3(1, 0, 0),
        up: Vector3(0, 1, 0),
      );
      expect(e.fill(close).count, 0);
    });
  });

  test(
    'Soft Depth Test is read (off by default, as module_particleemitter)',
    () {
      expect(_params(const {}).softDepthTest, isFalse);
      // fx_enderMiteSparkles, fx_fogBlurry: 6d8f6c5aa4794c52 true.
      expect(
        _params({'Emitter - Soft Depth Test': true}).softDepthTest,
        isTrue,
      );
    },
  );
}
