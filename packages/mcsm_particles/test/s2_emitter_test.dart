import 'dart:math' as math;

import 'dart:typed_data';

import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

S2EmitterKeys _keys(Map<String, Object?> m) => S2EmitterKeys((k) => m[k]);

void main() {
  test('the generator: xorshift128 from the exe\'s seeding', () {
    final r = S2Xorshift()..seed(3);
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
    expect(S2Xorshift().range(2, 2), 2);
    final u = S2Xorshift()..seed(7);
    for (var i = 0; i < 100; i++) {
      expect(u.unit(), inInclusiveRange(0, 1));
    }
  });

  test('a pre-rolled automatic emitter starts full, ages within life', () {
    final e = S2Emitter(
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
    );
    e.update(1 / 30, Matrix4.identity());
    expect(e.spawned.length, 40);
    for (final q in e.spawned) {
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
    final e = S2Emitter(
      _keys({
        'Emitter - Max Particles': 2,
        'Emitter - Pre Roll': true,
        'Emitter - Geometry Type': 2,
      }),
      null,
      null,
      clockSeed: 4,
    );
    final turn = Quaternion.axisAngle(Vector3(1, 0, 0), math.pi / 2);
    e.update(1 / 30, Matrix4.compose(Vector3(1, 2, 3), turn, Vector3.all(1)));
    expect(e.spawned, isNotEmpty);
    for (final q in e.spawned) {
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
    final e = S2Emitter(
      _keys({
        'Emitter - Global Acceleration': [0.0, -2.0, 0.0],
      }),
      null,
      null,
      clockSeed: 1,
    );
    final b = S2Bucket('k', localSpace: false);
    final q = S2Particle(e)
      ..sizeX = 1
      ..sizeY = 1
      ..life = 10;
    b.particles.add(q);
    b.emitters.add(e);
    b.simulate(0.5);
    expect(q.velocity.y, -1.0);
    // The position takes the new velocity: −2 · 0.5 · 0.5.
    expect(q.position.y, -0.5);
  });

  test('the fill: four vertices, the exe\'s tangent, frame and colour', () {
    final e = S2Emitter(
      _keys({'Emitter - Global Alpha': 0.5}),
      null,
      null,
      clockSeed: 1,
    );
    final b = S2Bucket('k', localSpace: false);
    final q = S2Particle(e)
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
    b.particles.add(q);
    const layout = S2ParticleLayout();
    expect(layout.stride, 60);
    expect(const S2ParticleLayout(lighting: true).stride, 64);
    expect(const S2ParticleLayout(facing: true, rotation3d: true).stride, 92);
    final (bytes, n) = s2FillBucket(
      b,
      layout,
      S2FillView(Vector3.zero(), Vector3(0, 0, 1)),
      run: (_) => (2, 3),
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
    expect(s2QuadIndices(2).buffer.asUint16List(), [
      0, 1, 2, 2, 3, 0, 4, 5, 6, 6, 7, 4, //
    ]);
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
    final k = S2EmitterKeys(
      s2GroupKeys(
        (key) => key == 'Emitter - Effect Scale' ? 2.0 : null,
        (key) => group[key],
        (key) => defaults[key],
      ),
    );
    expect(k.volumeOffset, Vector3(0, 0, 0.15));
    // −90° about X takes the cone's +Z up (the torches' flames rise).
    expect(s2Rotate(k.localRotation, Vector3(0, 0, 1)).y, closeTo(1, 1e-6));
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
    final keys = s2GroupKeys(
      (k) => entry[k],
      s2NestedGroupKeys((k) => nested[k], (k) => owner[k], (k) => defaults[k]),
      (k) => defaults[k],
    );
    final e = S2Emitter(S2EmitterKeys(keys), null, null, clockSeed: 3);
    expect(e.keys.trigger, 3);
    final b = S2Bucket('k', localSpace: false);
    void frame() {
      e.update(1 / 30, Matrix4.identity());
      b.add(e);
      b.simulate(1 / 30);
    }

    frame();
    expect(b.particles, isEmpty, reason: 'off while the block shows');
    e.agentVisible = false;
    // The 0.05 s burst over its first two frames.
    frame();
    frame();
    expect(b.particles, hasLength(3), reason: 'the burst at the hide');
    for (var i = 0; i < 30; i++) {
      frame();
    }
    expect(b.particles, isEmpty, reason: 'the burst is not repeated');
  });
}
