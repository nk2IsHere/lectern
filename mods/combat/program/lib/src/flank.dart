// The way of an enemy to the side or the back of the one whom it fights, while
// another one attacks.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;

import 'foe.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'target.dart' show FoeView;

extension FoeFlank on Foe {
  /// Goes around the player to the side or the back.
  void flank(double dt, FoeView v) {
    think -= dt;
    if (think <= 0) {
      think = v.dice.between(1.6, 3.4);
      ring = v.dice.between(values.from, values.to);
      side = _freeSide(v);
    }
    final d = math.max(away, 0.1), nx = (v.x - x) / d, nz = (v.z - z) / d;
    final from = wrapAngle(libm.atan2(-nx, -nz) - v.look);
    // One who leaps waits where the player sees it.
    final left = wrapAngle(side * (leap == null ? 2.2 : 0.6) - from);
    // Around the player it goes the way that does not cross the front.
    final around = left.abs() < 0.2
        ? 0.0
        : (left.abs() > 2.6 ? side : left.sign);
    final near = clampDouble((away - ring) / 0.8, -1, 1);
    final speed = values.steps.walk * 0.85;
    final wx = nx * near - nz * around, wz = nz * near + nx * around;
    // The way in and the one around together are no faster than one of them.
    final all = rootOf(wx * wx + wz * wz);
    toward(wx, wz, all > 1 ? speed / all : speed);
  }

  /// The side of the player with fewer others, 1 for the left one.
  double _freeSide(FoeView v) {
    var left = 0.0;
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final a = wrapAngle(libm.atan2(o.x - v.x, o.z - v.z) - v.look);
      if (a.abs() > 0.4) left += a.sign;
    }
    if (left == 0) {
      final a = wrapAngle(libm.atan2(x - v.x, z - v.z) - v.look);
      if (a.abs() > 0.3) return a.sign;
      return v.dice.roll() < 0.5 ? -1 : 1;
    }
    return left > 0 ? -1 : 1;
  }
}
