import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Nodes that keep each anchor as seven float32 numbers, as the game
/// session's agents keep theirs.
class _FlatNodes implements AgentNodesInPlace {
  final m = <String, Float32List>{};

  @override
  JointValue? anchor(String agent) {
    final v = m[agent.toLowerCase()];
    if (v == null) return null;
    return JointValue(
      Quaternion(v[3], v[4], v[5], v[6]),
      Vector3(v[0], v[1], v[2]),
    );
  }

  @override
  bool anchorInto(String agent, Quaternion q, Vector3 t) {
    final v = m[agent.toLowerCase()];
    if (v == null) return false;
    q.setValues(v[3], v[4], v[5], v[6]);
    t.setValues(v[0], v[1], v[2]);
    return true;
  }

  @override
  void setAnchor(String agent, JointValue v) =>
      setAnchorParts(agent, v.rotation, v.translation);

  @override
  void setAnchorParts(String agent, Quaternion q, Vector3 t) {
    (m[agent.toLowerCase()] ??= Float32List(7))
      ..[0] = t.x
      ..[1] = t.y
      ..[2] = t.z
      ..[3] = q.x
      ..[4] = q.y
      ..[5] = q.z
      ..[6] = q.w;
  }
}

void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        {
          'name': 'sword',
          'kind': 'mesh',
          'skeleton': null,
          'translation': [0.0, 0.0, 5.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
      ],
    });
  });
  tearDown(() => fx.close());

  Object? noProps(String a, String k) => null;

  test('the Movers write the same anchors through in-place nodes as through '
      'nodes of values, frame after frame', () {
    final rng = math.Random(7);
    double r() => rng.nextDouble() * 2 - 1;
    JointValue value() {
      final q = Quaternion(r(), r(), r(), r())..normalize();
      return JointValue(q, Vector3(r(), r(), r()));
    }

    JointValue? maybe() => rng.nextInt(3) == 0 ? null : value();
    double weight() => rng.nextBool() ? 1.0 : rng.nextDouble();

    final flat = _FlatNodes();
    final byValue = AgentWorld(SliceIndex(fx.path));
    final inPlace = AgentWorld(SliceIndex(fx.path), nodes: flat);
    for (var frame = 0; frame < 200; frame++) {
      // Some frames leave the agent out of the states, as a released chore
      // does.
      final state = rng.nextInt(5) == 0
          ? null
          : AgentState(
              const {},
              const {},
              maybe(),
              weight(),
              maybe(),
              null,
              const {},
              maybe(),
              rng.nextDouble(),
              maybe(),
              weight(),
              maybe(),
            );
      final states = {'sword': ?state};
      byValue.update(states, noProps, dt: 1 / 30);
      inPlace.update(states, noProps, dt: 1 / 30);
      final a = byValue.local('sword'), b = inPlace.local('sword');
      expect(
        [...b.rotation.storage, ...b.translation.storage],
        [...a.rotation.storage, ...a.translation.storage],
        reason: 'frame $frame',
      );
    }
  });

  test('an agent that a chore fades in far away stands there at once with '
      'Original Game Fixes', () {
    double after(double way, {required bool fixes}) {
      final world = AgentWorld(SliceIndex(fx.path, fixes: fixes));
      final at = JointValue(Quaternion(0, 0, 0, 1), Vector3(way, 0, 5));
      final state = AgentState(
        const {},
        const {},
        at,
        0.25,
        null,
        null,
        const {},
        null,
        0,
        null,
        0,
        null,
      );
      world.update({'sword': state}, noProps, dt: 1 / 30);
      return world.local('sword').translation.x;
    }

    expect(after(20, fixes: false), 5);
    expect(after(20, fixes: true), 20);
    expect(after(2, fixes: true), 0.5);
  });
}
