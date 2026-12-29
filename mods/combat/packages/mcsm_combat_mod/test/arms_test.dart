import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  void near(Turn t, double x, double y, double z) {
    expect(t.vx, closeTo(x, 1e-6));
    expect(t.vy, closeTo(y, 1e-6));
    expect(t.vz, closeTo(z, 1e-6));
  }

  test('a turn follows its rules', () {
    final a = Turn()..setYaw(math.pi / 2), b = Turn();
    near(a..rotate(0, 0, 1), 1, 0, 0);
    b.setBetween(0, 0, 1, 0, 1, 0);
    near(b..rotate(0, 0, 1), 0, 1, 0);
    final c = Turn()..setProduct(a, b);
    // First b and then a.
    near(c..rotate(0, 1, 0), -1, 0, 0);
    final d = Turn()..setWithin(a, c);
    near(d..rotate(0, 0, 1), 0, 1, 0);
    near(
      b
        ..setBetween(1, 0, 0, -1, 0, 0)
        ..rotate(1, 0, 0),
      -1,
      0,
      0,
    );
    final k = 1 / math.sqrt(3);
    near(
      b
        ..setFacing(k, k, k)
        ..rotate(0, 0, 1),
      k,
      k,
      k,
    );
    // The up side of it stays in the plane of the height.
    b.rotate(1, 0, 0);
    expect(b.vy, closeTo(0, 1e-9));
  });

  test('the shield looks along its face at the side and in front', () {
    final v = rules().shield, s = ShieldArm(v);
    for (final (raised, face) in [(0.0, v.low.face), (1.0, v.up.face)]) {
      s.hold(raised, Turn());
      final now = Turn()..setProduct(s.arm.hand, s.grip);
      now.rotate(0, 0, -1);
      final l = math.sqrt(face.fold(0, (a, b) => a + b * b));
      near(now, face[0] / l, face[1] / l, face[2] / l);
      // It stands upright.
      now.rotate(1, 0, 0);
      expect(now.vy, closeTo(0, 1e-6));
    }
  });
}
