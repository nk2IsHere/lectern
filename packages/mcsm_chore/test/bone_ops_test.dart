import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  SkeletonJoint joint(Vector3 p, Vector3 a) =>
      SkeletonJoint('j', -1, JointValue(Quaternion.identity(), p), const {}, a);

  test('S = |localPos|, R = identity when the anim scale is uniform', () {
    final ops = boneOps(joint(Vector3(0, 2, 0), Vector3(1, 1, 1)));
    expect(ops.scale, closeTo(2, 1e-6));
    expect(ops.adjust, isNull);
  });

  test('a zero-length bone takes S = 1', () {
    expect(boneOps(joint(Vector3.zero(), Vector3(1, 1, 1))).scale, 1);
  });

  test('a non-uniform anim scale rotates m = normalize(n / A) onto n', () {
    final p = Vector3(1, 1, 0);
    final ops = boneOps(joint(p, Vector3(2, 1, 1)));
    expect(ops.scale, closeTo(math.sqrt2, 1e-6));
    final n = p.normalized();
    final m = Vector3(n.x / 2, n.y, n.z)..normalize();
    final r = JointOps.rotate(ops.adjust!, m);
    expect(r.x, closeTo(n.x, 1e-5));
    expect(r.y, closeTo(n.y, 1e-5));
  });
}
