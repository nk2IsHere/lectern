// The tunnels' drips meet fx_dripCollider, a collision plane with Bounce 0
// (formats/s2/particles.md "Affectors").
import 'package:mcsm_particles/minecraft2.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  // fx_dripCollider: turned −90° about X, so its +Z points up, at y 0.069.
  final world = Matrix4.compose(
    Vector3(0, 0.069, 27.9),
    Quaternion(-0.7071068, 0, 0, 0.7071068),
    Vector3.all(1),
  );
  ParticleGroup collider({double bounce = 0}) {
    final keys = <String, Object?>{
      'Affector - Type': {'mVal': 5},
      'Affector - Enabled': true,
      'Affector - Groups': [
        {r'$sym': '9a176f3bcdbe8bb7'},
      ],
      'Collider - Bounce': bounce,
    };
    expect(affectorGroups((k) => keys[k]), ['9a176f3bcdbe8bb7']);
    return ParticleGroup()..also((g) => addAffector(g, (k) => keys[k], world));
  }

  final store = ParticleStore();

  (Bucket, ParticleRecord) drip(ParticleGroup g, double y, double vy) {
    final e = Emitter(
      EmitterKeys(
        (k) => {
          'Emitter - Global Acceleration': [0.0, -1.5, 0.0],
        }[k],
      ),
      null,
      null,
      clockSeed: 1,
      store: store,
    )..group = g;
    final q = ParticleRecord()
      ..sizeX = 0.15
      ..sizeY = 0.15
      ..life = 2.3;
    q.position.setValues(3, y, 28);
    q.velocity.setValues(0, vy, 0);
    final b = Bucket(store, 'k', localSpace: false)..append(e, q);
    return (b, q);
  }

  test('the collider is a plane facing down through its place', () {
    final p = collider().planes.single;
    expect(p.normal.y, closeTo(-1, 1e-6));
    expect(p.d, closeTo(0.069, 1e-5));
  });

  test('a drip just past the floor is put back on it and stops', () {
    final (b, q) = drip(collider(), 0.05, -3);
    b
      ..simulate(1 / 30)
      ..at(0, q);
    // 0.019 past along its direction: back 0.019 · 1.01 + 0.001 above it,
    // its velocity reflected times bounce 0, no acceleration, no motion.
    expect(q.position.y, closeTo(0.069 + 0.019 * 0.01 + 0.001, 1e-6));
    expect(q.velocity.length, 0);
    expect(b.count, 1);
  });

  test('a drip more than 0.1 past the floor dies', () {
    final (b, _) = drip(collider(), -0.2, -3);
    b.simulate(1 / 30);
    expect(b.count, 0);
  });

  test('a drip above the floor falls freely', () {
    final (b, q) = drip(collider(), 1, -3);
    b
      ..simulate(0.1)
      ..at(0, q);
    expect(q.velocity.y, closeTo(-3.15, 1e-6));
  });
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
