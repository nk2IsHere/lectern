// The way of an enemy that prowls around the one whom it fights. It never comes
// straight on, runs a little way to a side, stops and runs on.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'gait.dart' show rootOf, sizeOf, wrapAngle;
import 'target.dart' show FoeView;
import 'values.dart';

/// The values of an enemy that prowls.
final class ProwlValues {
  ProwlValues(ValueMap v)
    : speed = v.number('speed', 0),
      slant = v.angle('slant', 40),
      arc = v.angle('arc', 75),
      runs = v.numbers('runs', const [0.6, 1.5]),
      stops = v.numbers('stops', const [0.15, 0.5]) {
    v.check();
  }

  /// The share of its speed with which it goes around, or 0 for an enemy that
  /// does not prowl.
  final double speed;

  /// The angle to the straight way at which it comes near, and the one to each
  /// side of the look of the other within which it goes to and fro.
  final double slant, arc;

  /// The least and the most seconds of a run and of a stop.
  final List<double> runs, stops;

  bool get isEmpty => speed <= 0;
}

/// The way of one enemy that prowls.
final class Prowl {
  Prowl(this._foe) : values = _foe.values.prowl;
  final Foe _foe;
  final ProwlValues values;

  /// The seconds until it stops or runs on, whether it stands, and its distance.
  double _left = 0, _ring = 4;
  bool _stands = true;

  /// Goes on by [dt] seconds without a turn to attack.
  void update(double dt, FoeView v) {
    final o = _foe, k = o.values;
    if (o.away > k.to + 1.5) {
      _stands = false;
      return comes(v, k.steps.walk);
    }
    if ((_left -= dt) <= 0) _next(v);
    final d = math.max(o.away, 0.1), nx = (v.x - o.x) / d, nz = (v.z - o.z) / d;
    // One who comes too near makes it go on at once.
    if (_stands && d > k.from - 0.6) return;
    final from = wrapAngle(libm.atan2(-nx, -nz) - v.look);
    if (sizeOf(from) > values.arc && from * o.side > 0) o.side = -o.side;
    final near = clampDouble((d - _ring) / 0.7, -1, 1);
    final along = rootOf(1 - 0.6 * near * near) * o.side;
    final speed = k.steps.walk * values.speed;
    o.toward(nx * near - nz * along, nz * near + nx * along, speed);
  }

  void _next(FoeView v) {
    _stands = !_stands;
    final k = _stands ? values.stops : values.runs, o = _foe;
    _left = v.dice.between(k[0], k[1]);
    if (_stands) return;
    _ring = v.dice.between(o.values.from, o.values.to);
    if (v.dice.roll() < 0.35) o.side = -o.side;
  }

  /// Comes near with the speed [speed], at an angle as far as the way is open.
  void comes(FoeView v, double speed) {
    final o = _foe, k = o.values;
    o.follow(v, speed);
    final dx = (v.x - o.x) / o.away, dz = (v.z - o.z) / o.away;
    final gx = v.at[0], gz = v.at[1];
    if (o.climbs || gx * dx + gz * dz < 0.93) return;
    // The side on which it goes around then.
    final a = -values.slant * o.side * clampDouble((o.away - k.to) / 3, 0, 1);
    final sn = libm.sin(a), cs = libm.cos(a);
    o.toward(gx * cs + gz * sn, gz * cs - gx * sn, speed);
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([_left, _ring])
    ..boolean(_stands);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _left = d[0];
    _ring = d[1];
    _stands = r.boolean();
  }
}
