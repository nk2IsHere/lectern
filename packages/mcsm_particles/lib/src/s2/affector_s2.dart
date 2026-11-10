import 'package:vector_math/vector_math.dart';

import 'keys_s2.dart';

/// A particle group's affectors as Minecraft2.exe's group lists them for
/// its buckets' simulation (formats/s2/particles.md "Affectors"): the
/// collision planes, the only affector type Ep201's emitters meet besides
/// the heckmouth's attractor and the next-time trailer's kill boxes, which
/// the port does not run yet.
class S2ParticleGroup {
  final planes = <S2CollisionPlane>[];
}

/// A collision plane as the group's list holds it: n · x + d = 0, with
/// particles where n · p + d ≥ 0 colliding, its `Collider - Bounce` (at
/// least 0) and `Collider - Life Drain`.
class S2CollisionPlane {
  S2CollisionPlane(this.normal, this.d, this.bounce, this.lifeDrain);
  final Vector3 normal;
  final double d, bounce, lifeDrain;
}

/// `Affector - Type`'s values (EnumParticleAffectorType, 1-based).
const s2AffectorCollisionPlane = 5;

/// The affector of keys [value] on an agent at [agentWorld] (exe frame),
/// added to [group] when it is an enabled collision plane. The plane goes
/// through the agent's place moved by `Affector - Local Position`, and its
/// normal is the opposite of the agent's +Z turned by `Affector - Local
/// Rotation`, plus the local position as the exe adds it (zero for every
/// Ep201 collider); `Affector - Groups` names the groups it joins.
void s2AddAffector(
  S2ParticleGroup group,
  Object? Function(String key) value,
  Matrix4 agentWorld,
) {
  if (value('Affector - Enabled') == false) return;
  final type = switch (value('Affector - Type')) {
    {'mVal': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => 2,
  };
  if (type != s2AffectorCollisionPlane) return;
  final local = _vec3(value('Affector - Local Position'));
  final rot = switch (value('Affector - Local Rotation')) {
    final Quaternion q => q,
    final List<Object?> l when l.length == 4 => Quaternion(
      (l[0] as num).toDouble(),
      (l[1] as num).toDouble(),
      (l[2] as num).toDouble(),
      (l[3] as num).toDouble(),
    ),
    _ => Quaternion.identity(),
  };
  final place = agentWorld.transformed3(local);
  final axis = agentWorld.rotated3(Vector3(0, 0, 1))..normalize();
  final b = s2Rotate(rot, axis)..add(local);
  final n = -b;
  final bounce = _num(value('Collider - Bounce'), 1);
  // Life Drain's setter keeps its value when given a negative one.
  final drain = _num(value('Collider - Life Drain'), 0);
  group.planes.add(
    S2CollisionPlane(
      n,
      -n.dot(place),
      bounce < 0 ? 0 : bounce,
      drain < 0 ? 0 : drain,
    ),
  );
}

/// The symbols of the groups an affector of keys [value] joins.
List<String> s2AffectorGroups(Object? Function(String key) value) => [
  for (final s in switch (value('Affector - Groups')) {
    final Iterable<Object?> l => l,
    _ => const <Object?>[],
  })
    if (s case {r'$sym': final String h}) h else if (s is String) s,
];

double _num(Object? v, double d) => v is num ? v.toDouble() : d;

Vector3 _vec3(Object? v) => switch (v) {
  final Vector3 x => x.clone(),
  final List<Object?> l when l.length == 3 => Vector3(
    (l[0] as num).toDouble(),
    (l[1] as num).toDouble(),
    (l[2] as num).toDouble(),
  ),
  _ => Vector3.zero(),
};
