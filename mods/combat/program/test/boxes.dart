// The drawn boxes of the bodies of a fight, by which the tests see that none is
// in another one.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:vector_math/vector_math.dart';

/// A box in the world: its middle and its axes with half of its lengths.
typedef Box = ({Vector3 at, List<Vector3> axes});

/// The joint and the corners of the head and of the two parts of the trunk, as the
/// meshes of all grown bodies have them.
const _parts = [
  ('head', [-0.25, -0.04, -0.26], [0.25, 0.47, 0.24]),
  ('spine4', [-0.26, -0.22, -0.13], [0.26, 0.28, 0.13]),
  ('spine1', [-0.26, -0.1, -0.13], [0.26, 0.25, 0.13]),
];

/// Those of the two parts of each leg.
const _Parts _legs = [
  ('leg_L', [-0.13, -0.34, -0.13], [0.13, 0, 0.13]),
  ('leg_R', [-0.13, -0.34, -0.13], [0.13, 0, 0.13]),
  ('knee_L', [-0.13, -0.41, -0.13], [0.13, 0, 0.13]),
  ('knee_R', [-0.13, -0.41, -0.13], [0.13, 0, 0.13]),
];

/// Those of the lower arms with the hands.
const _Parts _arms = [
  ('elbow_L', [-0.11, -0.11, 0.0], [0.11, 0.11, 0.43]),
  ('elbow_R', [-0.11, -0.11, 0.0], [0.11, 0.11, 0.43]),
];

typedef _Parts = List<(String, List<double>, List<double>)>;

List<Box> legsOf(GameSession g, GameAgent a) => _boxes(g, a, 1, _legs);
List<Box> armsOf(GameSession g, GameAgent a, {double size = 1}) =>
    _boxes(g, a, size, _arms);

/// The boxes of the head and of the trunk of [a], which is [size] times as large
/// as a grown body.
List<Box> boxesOf(GameSession g, GameAgent a, {double size = 1}) =>
    _boxes(g, a, size, _parts);

List<Box> _boxes(GameSession g, GameAgent a, double size, _Parts parts) {
  final sk = g.slice.skeleton(a.data.skeleton!)!;
  final (p, q) = a.world;
  final to = Matrix4.identity()
    ..setFromTranslationRotation(
      Vector3(p.x, p.y, p.z),
      Quaternion(q.x, q.y, q.z, q.w),
    );
  return [
    for (final (name, lo, hi) in parts)
      for (final j in sk.joints)
        if (j.name == name || j.name == symbolOf(name))
          if (g.runtime.world.jointLocal(a.name, j.name) case final m?)
            _box(to, m, lo, hi, size),
  ];
}

Box _box(
  Matrix4 to,
  Matrix4 joint,
  List<double> lo,
  List<double> hi,
  double size,
) {
  final mid = Vector3(
    (lo[0] + hi[0]) / 2,
    (lo[1] + hi[1]) / 2,
    (lo[2] + hi[2]) / 2,
  );
  return (
    at: to.transformed3(joint.transformed3(mid)..scale(size)),
    axes: [
      for (var i = 0; i < 3; i++)
        to.rotated3(joint.getColumn(i).xyz)
          ..normalize()
          ..scale((hi[i] - lo[i]) / 2 * size),
    ],
  );
}

/// The least gap between a box of [a] and one of [b], 0 for boxes that touch.
double gapOf(List<Box> a, List<Box> b) => [
  for (final x in a)
    for (final y in b) math.max(0.0, -_over(x, y)),
].reduce(math.min);

/// How deep [a] is in [b], 0 for boxes that do not touch.
double _depth(Box a, Box b) => math.max(0, _over(a, b));

/// How far [a] is in [b] along the axis of the least room. It is negative for the
/// gap between two that do not touch.
double _over(Box a, Box b) {
  final d = b.at - a.at;
  var least = double.infinity;
  for (final n in [
    ...a.axes,
    ...b.axes,
    for (final x in a.axes)
      for (final y in b.axes) x.cross(y),
  ]) {
    final l = n.length;
    if (l < 1e-6) continue;
    var room = 0.0;
    for (final x in [...a.axes, ...b.axes]) {
      room += n.dot(x).abs() / l;
    }
    final over = room - d.dot(n).abs() / l;
    least = math.min(least, over);
  }
  return least;
}

/// How deep the head or the trunk of one is in that of the other.
double depthOf(List<Box> a, List<Box> b) {
  var out = 0.0;
  for (final x in a) {
    for (final y in b) {
      out = math.max(out, _depth(x, y));
    }
  }
  return out;
}
