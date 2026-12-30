// The places at which more enemies come into a fight.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;

import 'fight.dart';
import 'gait.dart' show rootOf, wrapAngle;

/// Looks for the places at which more enemies come into [fight].
final class Arrivals {
  Arrivals(this.fight);
  final Fight fight;

  /// The x, the y and the z of the place that [find] found.
  final at = Float64List(3);

  /// The one of the places [a] and [b] that lies farther behind the player, seen
  /// from the middle of the fight's ground. Who comes from there drives the
  /// player back to the middle.
  List<double> _outer(List<double> a, List<double> b) {
    final f = fight;
    final (mx, mz) = f.values.place.limits.middle;
    final dx = f.x - mx, dz = f.z - mz;
    final first = (a[0] - f.x) * dx + (a[1] - f.z) * dz;
    return first >= (b[0] - f.x) * dx + (b[1] - f.z) * dz ? a : b;
  }

  /// Whether a living enemy still stands at [x], [z].
  bool _isTaken(double x, double z) {
    final foes = fight.foes, least = fight.values.bodies.among;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i], dx = o.x - x, dz = o.z - z;
      if (o.alive && dx * dx + dz * dz < least * least) return true;
    }
    return false;
  }

  /// Looks for a place at which one who falls into the fight comes down, into
  /// [at]. It is in the half of the frame beside the player, some metres behind
  /// the player, so that one sees the whole fall.
  bool _findBeside() {
    final f = fight, c = f.follow, dice = f.eyes.dice;
    // The camera looks over a shoulder, and the other side of the frame is open.
    final off = -f.camera.shoulder.side * dice.between(0.12, 0.3);
    final a = c.yaw + off, r = c.away + dice.between(4.8, 6.2);
    final px = c.x + libm.sin(a) * r, pz = c.z + libm.cos(a) * r;
    if (f.ground.nearest(px, f.y, pz, at) > 0.7) return false;
    final dx = at[0] - f.x, dz = at[2] - f.z;
    return dx * dx + dz * dz > 4.2 * 4.2 && !_isTaken(at[0], at[2]);
  }

  /// Looks for a place on the ground that the player does not see, into [at].
  /// After some seconds without one, as at the end of a street, it takes one
  /// far away in the view, and then any. One who [falls] into the fight comes
  /// down before the player, nearer than the others.
  bool find({bool falls = false}) {
    final f = fight, c = f.follow, ground = f.ground, x = f.x, z = f.z;
    final dice = f.eyes.dice, late = f.enemies.waves.waited;
    final come = f.values.place.come;
    // Against a wall there is no such place, and it comes from anywhere.
    if (falls && late < 3) return _findBeside();
    for (var i = 0; i < 6; i++) {
      final double px, pz;
      if (come.isEmpty) {
        final a = dice.between(-math.pi, math.pi);
        final r = dice.between(9, late > 1.5 ? 24 : 17);
        px = x + libm.sin(a) * r;
        pz = z + libm.cos(a) * r;
      } else {
        final p = _outer(
          come[(dice.roll() * come.length).floor()],
          come[(dice.roll() * come.length).floor()],
        );
        px = p[0];
        pz = p[1];
      }
      if (!ground.nearest(px, f.y, pz, at).isFinite) continue;
      final tx = at[0], ty = at[1] + 1.2, tz = at[2];
      final dx = tx - x, dz = tz - z, away = rootOf(dx * dx + dz * dz);
      if (away < 8.5 || f.eyes.crowd.clear(tx, tz, 1.5)) continue;
      if (_isTaken(tx, tz)) continue;
      if (late > 4 || late > 1.5 && away > 15) return true;
      final off = wrapAngle(libm.atan2(tx - c.x, tz - c.z) - c.yaw).abs();
      if (off > 0.9 || ground.flight(c.x, c.y, c.z, tx, ty, tz) < 1) {
        return true;
      }
    }
    return false;
  }
}
