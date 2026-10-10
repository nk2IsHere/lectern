import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  MixEntry<double> e(
    double v, {
    int priority = 0,
    double weight = 1,
    double additiveMix = 1,
    bool additive = false,
  }) => MixEntry(
    v,
    priority: priority,
    weight: weight,
    additiveMix: additiveMix,
    additive: additive,
  );
  double mix(List<MixEntry<double>> es, [double base = 0]) =>
      mixValues(es, base, const FloatOps());

  test('equal priorities average by weight', () {
    expect(mix([e(2), e(4)]), 3);
    expect(mix([e(2, weight: 0.5), e(4, weight: 0.5)], 10), closeTo(6.5, 1e-9));
  });

  test('a full-weight higher priority replaces the lower', () {
    expect(mix([e(1, priority: 1), e(5, priority: 10)]), 5);
  });

  test('a partial higher priority lerps over the lower', () {
    expect(
      mix([e(1, priority: 1), e(5, priority: 10, weight: 0.25)]),
      closeTo(0.25 * 5 + 0.75 * 1, 1e-9),
    );
  });

  test('a zero-weight entry is ignored; nothing left gives the base', () {
    expect(mix([e(7, weight: 0), e(1)]), 1);
    expect(mix([e(7, weight: 1e-6)], 3), 3);
  });

  test('additive layers add their weighted delta after the pose', () {
    expect(mix([e(1), e(2, additive: true, weight: 0.5)]), 2);
  });

  test(
    'an additive blocker (mask 1, weight 1) hides lower additive layers',
    () {
      expect(
        mix([
          e(1),
          e(0, priority: 50, additiveMix: 0, additive: true),
          e(2, priority: 10, additive: true),
        ]),
        1,
      );
      // At weight 0.5 it lets half the lower delta through: 1 + 0.5·2.
      expect(
        mix([
          e(1),
          e(0, priority: 50, additiveMix: 0, weight: 0.5, additive: true),
          e(2, priority: 10, additive: true),
        ]),
        closeTo(2, 1e-9),
      );
    },
  );

  test('strings: the highest priority with weight wins', () {
    final es = [
      MixEntry('low', priority: 1),
      MixEntry('high', priority: 9),
      MixEntry('muted', priority: 20, weight: 0),
    ];
    expect(mixValues(es, 'base', const StepOps<String>()), 'high');
    expect(mixValues(<MixEntry<String>>[], 'base', const StepOps()), 'base');
  });

  test('quaternions: q and −q at equal weight give q (sign alignment)', () {
    final q = Quaternion.axisAngle(Vector3(0, 0, 1), 0.7);
    final r = mixValues(
      [
        MixEntry(JointValue(q, Vector3.zero())),
        MixEntry(JointValue(-q, Vector3.zero())),
      ],
      JointValue.identity(),
      const JointOps(),
    );
    expect(r.rotation.w, closeTo(q.w, 1e-6));
    expect(r.rotation.z, closeTo(q.z, 1e-6));
  });

  test('additive joints compose in stored space: T + Q·Ta, Q ⊗ Qa', () {
    final q = Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2);
    final qa = Quaternion.axisAngle(Vector3(1, 0, 0), 0.4);
    final r = mixValues(
      [
        MixEntry(JointValue(q, Vector3(1, 0, 0))),
        MixEntry(JointValue(qa, Vector3(1, 0, 0)), additive: true),
      ],
      JointValue.identity(),
      const JointOps(),
    );
    // Q·(1,0,0) with Q = 90° about z is (0,1,0).
    expect(r.translation.x, closeTo(1, 1e-6));
    expect(r.translation.y, closeTo(1, 1e-6));
    final want = JointOps.mul(q, qa);
    expect(r.rotation.x, closeTo(want.x, 1e-6));
    expect(r.rotation.w, closeTo(want.w, 1e-6));
  });

  test('pose: a bone mask of 0 on joint 0 leaves the lower layer there', () {
    JointValue at(double x) =>
        JointValue(Quaternion.identity(), Vector3(x, 0, 0));
    final low = PoseEntry([at(1), at(1)], priority: 1);
    final high = PoseEntry([at(9), at(9)], priority: 10, boneMask: [0, 1]);
    final p = mixPose([low, high], [at(0), at(0)]);
    expect(p[0].translation.x, 1);
    expect(p[1].translation.x, 9);
  });

  test('pose: joints an entry has no value for fall through', () {
    final p = mixPose(
      [
        PoseEntry([null, JointValue(Quaternion.identity(), Vector3(5, 0, 0))]),
      ],
      [JointValue.identity(), JointValue.identity()],
    );
    expect(p[0].translation.x, 0);
    expect(p[1].translation.x, 5);
  });
}
