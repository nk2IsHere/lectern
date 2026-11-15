import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

void main() {
  // FrameAcc is Vec and Quat's composition in place: the same values bit
  // for bit, so the frame source and the NavCam solver give what the object
  // forms gave.
  test('FrameAcc composes and localises as Vec and Quat do', () {
    final r = math.Random(5);
    double n() => r.nextDouble() * 20 - 10;
    Quat q() => Quat(n(), n(), n(), n()).normalized();
    for (var i = 0; i < 2000; i++) {
      final p0 = Vec(n(), n(), n()), q0 = q();
      final p1 = Vec(n(), n(), n()), q1 = q();
      final t = Vec(n(), n(), n());
      final wp = p0 + q0.rotate(p1), wq = q0 * q1;
      final l = wq.conj.rotate(t - wp);
      final acc = FrameAcc()
        ..set(p0.x, p0.y, p0.z, q0.x, q0.y, q0.z, q0.w)
        ..compose(p1.x, p1.y, p1.z, q1.x, q1.y, q1.z, q1.w)
        ..toLocal(t.x, t.y, t.z);
      expect(
        [acc.px, acc.py, acc.pz, acc.qx, acc.qy, acc.qz, acc.qw],
        [wp.x, wp.y, wp.z, wq.x, wq.y, wq.z, wq.w],
      );
      expect([acc.lx, acc.ly, acc.lz], [l.x, l.y, l.z]);
    }
  });
}
