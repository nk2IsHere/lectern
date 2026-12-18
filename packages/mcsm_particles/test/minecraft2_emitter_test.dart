import 'dart:math' as math;

import 'dart:typed_data';

import 'package:mcsm_particles/minecraft2.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

EmitterKeys _keys(Map<String, Object?> m) => EmitterKeys((k) => m[k]);

final _store = ParticleStore();

/// The particles that [e]'s last update spawned.
List<ParticleRecord> _spawned(Emitter e) => [
  for (var i = 0; i < e.spawnedCount; i++) e.spawnedAt(i),
];

void main() {
  test('the generator: xorshift128 from the exe\'s seeding', () {
    final r = Xorshift()..seed(3);
    // (s, s², s³, s⁴) and Marsaglia's step, worked by hand.
    var x = 3, y = 9, z = 27, w = 81;
    for (var i = 0; i < 4; i++) {
      final t = (x ^ (x << 11)) & 0xffffffff;
      x = y;
      y = z;
      z = w;
      w = (w ^ (w >>> 19) ^ t ^ (t >>> 8)) & 0xffffffff;
      expect(r.next(), w);
    }
    expect(Xorshift().range(2, 2), 2);
    final u = Xorshift()..seed(7);
    for (var i = 0; i < 100; i++) {
      expect(u.unit(), inInclusiveRange(0, 1));
    }
  });

  test('a pre-rolled automatic emitter starts full, ages within life', () {
    final e = Emitter(
      _keys({
        'Emitter - Max Particles': 40,
        'Emitter - PP Lifespan Min': 20.0,
        'Emitter - PP Lifespan Max': 20.0,
        'Emitter - Pre Roll': true,
        'Emitter - Spawn Volume Size': [2.0, 2.0, 2.0],
      }),
      null,
      null,
      clockSeed: 5,
      store: _store,
    );
    e.update(1 / 30, Matrix4.identity());
    expect(e.spawnedCount, 40);
    for (final q in _spawned(e)) {
      expect(q.age, inExclusiveRange(0, q.life));
      // A box spans ± half the size.
      for (var c = 0; c < 3; c++) {
        expect(q.position[c].abs(), lessThanOrEqualTo(1.0));
      }
    }
  });

  test('a quad starts from its agent\'s world rotation (Particle Agent 3D '
      'Rotation) [ORACLE2 ep201 Sea Temple Exterior cs_EXIT_1 2.2 s: '
      'fx_shockwave\'s NORMAL1 is its agent\'s rotation]', () {
    final e = Emitter(
      _keys({
        'Emitter - Max Particles': 2,
        'Emitter - Pre Roll': true,
        'Emitter - Geometry Type': 2,
      }),
      null,
      null,
      clockSeed: 4,
      store: _store,
    );
    final turn = Quaternion.axisAngle(Vector3(1, 0, 0), math.pi / 2);
    e.update(1 / 30, Matrix4.compose(Vector3(1, 2, 3), turn, Vector3.all(1)));
    expect(_spawned(e), isNotEmpty);
    for (final q in _spawned(e)) {
      final r = q.quaternion;
      expect(
        [r.x, r.y, r.z, r.w],
        [
          closeTo(turn.x, 1e-6),
          closeTo(0, 1e-6),
          closeTo(0, 1e-6),
          closeTo(turn.w, 1e-6),
        ],
      );
    }
  });

  test('the simulation integrates velocity first', () {
    final e = Emitter(
      _keys({
        'Emitter - Global Acceleration': [0.0, -2.0, 0.0],
      }),
      null,
      null,
      clockSeed: 1,
      store: _store,
    );
    final b = Bucket(_store, 'k', localSpace: false);
    final q = ParticleRecord()
      ..sizeX = 1
      ..sizeY = 1
      ..life = 10;
    b
      ..append(e, q)
      ..simulate(0.5)
      ..at(0, q);
    expect(q.velocity.y, -1.0);
    // The position takes the new velocity: −2 · 0.5 · 0.5.
    expect(q.position.y, -0.5);
  });

  test('the fill: four vertices, the exe\'s tangent, frame and colour', () {
    final e = Emitter(
      _keys({'Emitter - Global Alpha': 0.5}),
      null,
      null,
      clockSeed: 1,
      store: _store,
    );
    final b = Bucket(_store, 'k', localSpace: false);
    final q = ParticleRecord()
      ..position.setValues(0, 0, 5)
      ..sizeX = 0.2
      ..sizeY = 0.1
      ..life = 2
      ..age = 0.5
      ..rotation = 0.5
      ..frameIndex = 0
      ..frameRate = 4
      ..r = 0.5
      ..g = 0.25
      ..b = 0
      ..a = 0.5;
    b.append(e, q);
    const layout = ParticleLayout();
    expect(layout.stride, 60);
    expect(const ParticleLayout(lighting: true).stride, 64);
    expect(const ParticleLayout(facing: true, rotation3d: true).stride, 92);
    // One run from frame 2, three frames long.
    const sprite = SpriteDef(
      texture: null,
      columns: 4,
      rows: 4,
      size: (1, 1),
      blendMode: 1,
      animations: [SpriteAnimation('a', 2, 3)],
    );
    _store.writeLooks();
    final (bytes, n) = fillBucket(
      b,
      layout,
      FillView(Vector3.zero(), Vector3(0, 0, 1)),
      sprite: _store.sprites.rowOf(sprite),
    );
    expect(n, 1);
    final f = ByteData.sublistView(bytes);
    double at(int v, int i) => f.getFloat32(v * 60 + i * 4, Endian.little);
    expect(at(0, 2), 5);
    // (sx cos r, −sy sin r, sx sin r, sy cos r) with r = rotation.
    expect(at(0, 4), closeTo(0.2 * 0.8775826, 1e-6));
    expect(at(0, 5), closeTo(-0.1 * 0.4794255, 1e-6));
    // Age over life, row, frame (fmod(age · rate, count) + start), next.
    expect(at(0, 8), 0.25);
    expect(at(0, 10), closeTo(4.0, 1e-6));
    expect(at(0, 11), closeTo(2.0, 1e-6));
    // Colour bytes: trunc(c · 255); alpha faded by Global Alpha.
    expect(bytes.sublist(48, 52), [127, 63, 0, 63]);
    expect(at(3, 13), -1);
    expect(at(3, 14), 1);
    expect(quadIndices(2).buffer.asUint16List(), [
      0, 1, 2, 2, 3, 0, 4, 5, 6, 6, 7, 4, //
    ]);
  });

  test('a bucket\'s box widens each place by its reach', () {
    final keys = _keys({'Emitter - Geometry Scale': 2.0});
    final e = Emitter(keys, null, null, clockSeed: 1, store: _store);
    final b = Bucket(_store, 'k', localSpace: false);
    b.append(
      e,
      ParticleRecord()
        ..position.setValues(1, 2, 3)
        ..sizeX = 0.25
        ..sizeY = 0.5
        ..life = 1,
    );
    _store.writeLooks();
    final r = (2 * 0.5 + keys.radiusBias) * 2;
    expect(b.box(), [1 - r, 2 - r, 3 - r, 1 + r, 2 + r, 3 + r]);
  });

  test('a wide colour keeps the byte steps up to 1 and the range above', () {
    final e = Emitter(_keys({}), null, null, clockSeed: 1, store: _store);
    final b = Bucket(_store, 'k', localSpace: false);
    b.append(
      e,
      ParticleRecord()
        ..position.setValues(0, 0, 5)
        ..life = 2
        ..r = 1.5
        ..g = 0.5
        ..b = 0
        ..a = 0.5,
    );
    const wide = ParticleLayout(wideColour: true);
    expect(wide.stride, 76);
    expect(wide.attributes[('COLOR', 0)], ('R32G32B32A32_FLOAT', 60));
    _store.writeLooks();
    final (bytes, _) = fillBucket(
      b,
      wide,
      FillView(Vector3.zero(), Vector3(0, 0, 1)),
      sprite: 0,
    );
    final f = ByteData.sublistView(bytes);
    double at(int i) => f.getFloat32(60 + i * 4, Endian.little);
    expect(bytes.sublist(48, 52), [255, 127, 0, 127]);
    expect(at(0), 1.5);
    expect(at(1), closeTo(127 / 255, 1e-7));
    expect(at(2), 0);
    expect(at(3), closeTo(127 / 255, 1e-7));
    // A gain lifts the colour and leaves the alpha and the bytes.
    final (lifted, _) = fillBucket(
      b,
      wide,
      FillView(Vector3.zero(), Vector3(0, 0, 1)),
      sprite: 0,
      gain: 4,
    );
    final l = ByteData.sublistView(lifted);
    expect(l.getFloat32(60, Endian.little), 6);
    expect(l.getFloat32(72, Endian.little), closeTo(127 / 255, 1e-7));
    expect(lifted.sublist(48, 52), [255, 127, 0, 127]);
  });

  test('a VFX group\'s set keys replace its emitters\'', () {
    final group = <String, Object?>{
      'Emitters - Local Rotation': [-0.7071068, 0.0, 0.0, 0.7071068],
      'Emitters - Spawn Volume Offset': [0.0, 0.0, 0.15],
      'Emitters - Effect Scale': -1.0,
      'Emitters - Enabled': true,
    };
    final defaults = <String, Object?>{
      'Emitters - Local Rotation': [0.0, 0.0, 0.0, 1.0],
      'Emitters - Spawn Volume Offset': [0.0, 0.0, 0.0],
      'Emitters - Effect Scale': -1.0,
    };
    final k = EmitterKeys(
      groupKeysOf(
        (key) => key == 'Emitter - Effect Scale' ? 2.0 : null,
        (key) => group[key],
        (key) => defaults[key],
      ),
    );
    expect(k.volumeOffset, Vector3(0, 0, 0.15));
    // −90° about X takes the cone's +Z up (the torches' flames rise).
    expect(quatRotate(k.localRotation, Vector3(0, 0, 1)).y, closeTo(1, 1e-6));
    expect(k.effectScale, 2.0);
  });

  test('AgentVisInvert enables a group\'s emitters when its agent hides, '
      'and a finished burst stays off', () {
    // obj_destructibleTntBlock: a VFX group owning fxg_explosionTNT, its
    // Trigger Enable AgentVisInvert (3) pushed onto the nested group.
    final defaults = <String, Object?>{
      'Emitters - Trigger Enable': {'mVal': 4},
      'Emitters - Enabled': true,
    };
    final owner = <String, Object?>{
      'Emitters - Trigger Enable': {'mVal': 3},
      'Emitters - Enabled': false,
    };
    final nested = <String, Object?>{'Emitters - Enabled': false};
    final entry = <String, Object?>{
      'Emitter - Enabled': false,
      'Emitter - Max Particles': 3,
      'Emitter - Spawn Burst Duration': 0.05,
      'Emitter - PP Lifespan Min': 0.2,
      'Emitter - PP Lifespan Max': 0.2,
    };
    final keys = groupKeysOf(
      (k) => entry[k],
      nestedGroupKeys((k) => nested[k], (k) => owner[k], (k) => defaults[k]),
      (k) => defaults[k],
    );
    final e = Emitter(
      EmitterKeys(keys),
      null,
      null,
      clockSeed: 3,
      store: _store,
    );
    expect(e.keys.trigger, 3);
    final b = Bucket(_store, 'k', localSpace: false);
    void frame() {
      e.update(1 / 30, Matrix4.identity());
      b.add(e);
      b.simulate(1 / 30);
    }

    frame();
    expect(b.count, 0, reason: 'off while the block shows');
    e.agentVisible = false;
    // The 0.05 s burst over its first two frames.
    frame();
    frame();
    expect(b.count, 3, reason: 'the burst at the hide');
    for (var i = 0; i < 30; i++) {
      frame();
    }
    expect(b.count, 0, reason: 'the burst is not repeated');
  });

  // fx_fireworkExplosionTrails (Ep202 Wonderland): Spawn Shape 5 (Particle),
  // Max Particles From 2 (SpawnVolParticleCount), Stride 3: its count is
  // the source bucket's live particles times the stride, none without a
  // source emitter, and each spawn sits on a source particle with half its
  // velocity. (formats/s2/particles.md "Particle sources")
  test('a Particle-shape emitter spawns on its source\'s particles', () {
    EmitterKeys keys() => _keys({
      'Emitter - Max Particles': 200,
      'Emitter - Max Particle Stride': 3,
      'Emitter - Max Particles From': 2,
      'Emitter - Spawn Shape': 5,
      'Emitter - PP Inherit Particle Velocity': 0.5,
      'Emitter - Pre Roll': true,
    });
    final trails = Emitter(keys(), null, null, clockSeed: 9, store: _store);
    trails.update(1 / 30, Matrix4.identity());
    expect(trails.maxCount, 0);
    expect(trails.spawnedCount, 0);
    final source = Emitter(keys(), null, null, clockSeed: 3, store: _store);
    final far = Vector3(10, 20, 30), up = Vector3(0, 4, 0);
    final sources = Bucket(_store, 's', localSpace: false);
    for (var i = 0; i < 4; i++) {
      sources.append(
        source,
        ParticleRecord()
          ..position.setFrom(far + Vector3(i.toDouble(), 0, 0))
          ..velocity.setFrom(up),
      );
    }
    final fed = Emitter(keys(), null, null, clockSeed: 9, store: _store)
      ..source = sources;
    expect(fed.maxCount, 12);
    fed.update(1 / 30, Matrix4.translation(Vector3(1, 2, 3)));
    expect(_spawned(fed), isNotEmpty);
    for (final q in _spawned(fed)) {
      // On a source particle (an unset volume is a point), not at the
      // emitter's own place, before the spawn's pre-advance by its age.
      final d = q.position - q.velocity * q.age - far;
      expect(d.y.abs() + d.z.abs(), lessThan(1e-3));
      expect(d.x, inInclusiveRange(-1e-3, 3.001));
      expect(q.velocity.y, closeTo(2, 1e-6));
    }
    final empty = Emitter(keys(), null, null, clockSeed: 9, store: _store)
      ..source = Bucket(_store, 'e', localSpace: false);
    empty.update(1 / 30, Matrix4.identity());
    expect(empty.spawnedCount, 0);
  });

  // Ep201's guardian beam (fx_guardianBeamSegment: Spawn Shape 4,
  // ToTarget): each particle sits the sweep's z share of its order fraction
  // along the way from the emitter to its target agent; with no target the
  // box alone. (formats/s2/particles.md "Particle sources")
  test('a ToTarget emitter spreads its particles towards the target', () {
    final keys = _keys({
      'Emitter - Max Particles': 11,
      'Emitter - Spawn Shape': 4,
      'Emitter - Spawn Volume Randomization': [0.0, 0.0, 0.0],
      'Emitter - Pre Roll': true,
    });
    final e = Emitter(keys, null, null, clockSeed: 2, store: _store)
      ..target = Vector3(10, 0, 0);
    e.update(1 / 30, Matrix4.identity());
    expect(_spawned(e), isNotEmpty);
    final xs = [
      for (final q in _spawned(e)) (q.position - q.velocity * q.age).x,
    ];
    // An unset volume is a point at the emitter: the places lie on the way.
    for (final x in xs) {
      expect(x, inInclusiveRange(-1e-3, 10.001));
    }
    expect(xs.reduce(math.max), greaterThan(5));
    // A turned emitter (the beam aims its z at the target) keeps its places
    // on the world line to the target: the place is not turned.
    final aimed = Emitter(keys, null, null, clockSeed: 2, store: _store)
      ..target = Vector3(11, 2, 3);
    aimed.update(
      1 / 30,
      Matrix4.compose(
        Vector3(1, 2, 3),
        Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2),
        Vector3.all(1),
      ),
    );
    expect(_spawned(aimed), isNotEmpty);
    for (final q in _spawned(aimed)) {
      final p = q.position - q.velocity * q.age;
      expect((p.y - 2).abs() + (p.z - 3).abs(), lessThan(1e-3));
      expect(p.x, inInclusiveRange(1 - 1e-3, 11.001));
    }
  });

  test('keys hold while every key they read reads the same', () {
    final m = <String, Object?>{
      'Emitter - Max Particles': 40,
      'Emitter - Global Alpha': 0.0,
      'Emitter - Local Position': Vector3(1, 2, 3),
      'Emitter - Properties': {'file': 'smoke.particle'},
      'Render Material Time': 0.25,
    };
    final keys = _keys(m);
    Object? read(String k) => m[k];
    expect(keys.readsSame(read), isTrue);
    // A key the emitter does not read.
    m['Render Material Time'] = 0.5;
    expect(keys.readsSame(read), isTrue);
    m['Emitter - Global Alpha'] = -0.0;
    expect(keys.readsSame(read), isFalse);
    m['Emitter - Global Alpha'] = 0.0;
    (m['Emitter - Local Position']! as Vector3).x = 5;
    expect(keys.readsSame(read), isFalse);
    m['Emitter - Local Position'] = Vector3(1, 2, 3);
    m['Emitter - Properties'] = {'file': 'fire.particle'};
    expect(keys.readsSame(read), isFalse);
    m['Emitter - Properties'] = {'file': 'smoke.particle'};
    m['Emitter - Max Particles'] = 40.0;
    expect(keys.readsSame(read), isFalse);
    m['Emitter - Max Particles'] = 40;
    expect(keys.readsSame(read), isTrue);
  });
}
