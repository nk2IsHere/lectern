import 'dart:math' as math;

import 'package:prismarine_snap/prismarine_snap.dart';

import 'feet.dart';
import 'gait.dart' show easeShare;
import 'values_fight.dart';

/// The jumps of a body and what its legs show of them.
final class Jump {
  Jump(this.values);
  final JumpValues values;

  /// The seconds since the press that waits for the ground, or -1.
  double _press = -1;

  /// How far the legs are drawn up in the air and bent after a landing, 0 to 1.
  double tuck = 0, bend = 0;

  /// Whether the body jumped off in this frame.
  bool jumped = false;

  void press() => _press = 0;

  /// Goes on by [dt] seconds after a move of [feet]. A press a little before the
  /// landing jumps at once. [may] is false for a body that is too tired.
  void update(double dt, Feet feet, {required bool may}) {
    jumped = false;
    if (feet.landed > 0) bend = math.min(1, feet.landed / 9);
    final up = feet.inAir;
    tuck += ((up ? 1 : 0) - tuck) * easeShare(dt, up ? 0.07 : 0.05);
    bend -= bend * easeShare(dt, 0.09);
    if (tuck < 1e-3) tuck = 0;
    if (bend < 1e-3) bend = 0;
    if (_press < 0) return;
    if (may && feet.jump(values.height)) {
      jumped = true;
      _press = -1;
      return;
    }
    _press += dt;
    if (_press > values.early) _press = -1;
  }

  void snapWrite(SnapWriter w) => w.doubles([_press, tuck, bend]);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _press = d[0];
    tuck = d[1];
    bend = d[2];
  }
}
