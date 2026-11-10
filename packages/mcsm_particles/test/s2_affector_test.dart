// The tunnels' drips meet fx_dripCollider, a collision plane with Bounce 0
// (formats/s2/particles.md "Affectors").
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  // fx_dripCollider: turned −90° about X, so its +Z points up, at y 0.069.
  final world = Matrix4.compose(
    Vector3(0, 0.069, 27.9),
    Quaternion(-0.7071068, 0, 0, 0.7071068),
    Vector3.all(1),
  );
  S2ParticleGroup collider({double bounce = 0}) {
    final keys = <String, Object?>{
      'Affector - Type': {'mVal': 5},
      'Affector - Enabled': true,
      'Affector - Groups': [
        {r'$sym': '9a176f3bcdbe8bb7'},
      ],
      'Collider - Bounce': bounce,
    };
    expect(s2AffectorGroups((k) => keys[k]), ['9a176f3bcdbe8bb7']);
    return S2ParticleGroup()
      ..also((g) => s2AddAffector(g, (k) => keys[k], world));
  }

  (S2Bucket, S2Particle) drip(S2ParticleGroup g, double y, double vy) {
    final e = S2Emitter(
      S2EmitterKeys(
        (k) => {
          'Emitter - Global Acceleration': [0.0, -1.5, 0.0],
        }[k],
      ),
      null,
      null,
      clockSeed: 1,
    )..group = g;
    final q = S2Particle(e)
      ..sizeX = 0.15
      ..sizeY = 0.15
      ..life = 2.3;
    q.position.setValues(3, y, 28);
    q.velocity.setValues(0, vy, 0);
    final b = S2Bucket('k', localSpace: false)
      ..particles.add(q)
      ..emitters.add(e);
    return (b, q);
  }

  test('the collider is a plane facing down through its place', () {
    final p = collider().planes.single;
    expect(p.normal.y, closeTo(-1, 1e-6));
    expect(p.d, closeTo(0.069, 1e-5));
  });

  test('a drip just past the floor is put back on it and stops', () {
    final (b, q) = drip(collider(), 0.05, -3);
    b.simulate(1 / 30);
    // 0.019 past along its direction: back 0.019 · 1.01 + 0.001 above it,
    // its velocity reflected times bounce 0, no acceleration, no motion.
    expect(q.position.y, closeTo(0.069 + 0.019 * 0.01 + 0.001, 1e-6));
    expect(q.velocity.length, 0);
    expect(b.particles, [q]);
  });

  test('a drip more than 0.1 past the floor dies', () {
    final (b, _) = drip(collider(), -0.2, -3);
    b.simulate(1 / 30);
    expect(b.particles, isEmpty);
  });

  test('a drip above the floor falls freely', () {
    final (b, q) = drip(collider(), 1, -3);
    b.simulate(0.1);
    expect(q.velocity.y, closeTo(-3.15, 1e-6));
  });
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
