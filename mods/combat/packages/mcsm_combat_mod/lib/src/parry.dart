// The parry of the player, a guard that is raised shortly before a blow, and the
// enemies that stand open after it.
import 'dart:math' as math;

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'impact.dart' show SoundPick;
import 'values.dart';

/// The values of a parry.
final class ParryValues {
  ParryValues(ValueMap v)
    : bare = v.number('bare', 0.1),
      again = v.number('again', 0.5),
      angle = v.angle('angle', 80),
      opens = v.number('opens', 1.2),
      push = v.number('push', 0.9),
      stop = v.number('stop', 0.08),
      upper = v.numbers('upper', const [-0.85, -0.05, 0.5]),
      lower = v.numbers('lower', const [0.15, 0.5, 0.85]),
      blade = v.numbers('blade', const [0.97, 0.2, 0.15]),
      full = v.number('full', 0.06),
      fades = v.number('fades', 0.15),
      sounds = SoundPick.list(v, 'sounds') {
    v.check();
  }

  /// The seconds by which the window of a player without a shield is longer, and
  /// those from one try to the next.
  final double bare, again;

  /// The angle to each side of the look.
  final double angle;

  /// The seconds for which an enemy is open, and its way back.
  final double opens, push;

  /// The seconds for which both hold still.
  final double stop;

  /// The ways of the upper and of the lower arm and that of the blade in a parry
  /// without a shield, to the left, up and ahead.
  final List<double> upper, lower, blade;

  /// The seconds until the arm has that pose, and those in which it leaves it.
  final double full, fades;
  final List<SoundPick> sounds;
}

/// The parry of a fight's player.
final class Parry {
  Parry(this.fight);
  final Fight fight;
  ParryValues get values => fight.values.parry;

  /// The seconds since the guard went up for the last try, since the button went
  /// down and since the last parry.
  double since = 9, _press = 9, sinceHit = 9;
  bool _held = false, _up = false;

  /// The parries so far.
  int count = 0;

  /// The seconds in which a blow is parried.
  double get window =>
      fight.setting.parry + (fight.hands.hasShield ? 0.0 : values.bare);

  bool get isOpen => since < window;

  /// The share of the pose with the sword across the body. A shield has a pose
  /// of its own.
  double share = 0;

  /// Goes on by [dt] seconds. The player holds the button with [held], and the
  /// guard is free to go up with [can].
  void update(double dt, {required bool held, required bool can}) {
    final k = values;
    since = math.min(9, since + dt);
    sinceHit = math.min(9, sinceHit + dt);
    _press = held && !_held ? 0 : math.min(9, _press + dt);
    _held = held;
    final up = held && can;
    // A button that was held for long is no try.
    if (up && !_up && _press < 0.2 && since >= k.again) since = 0;
    _up = up;
    final crosses = isOpen && can && !fight.hands.hasShield;
    share = crosses
        ? math.min(1, share + dt / k.full)
        : math.max(0.0, share - dt / k.fades);
  }

  /// Whether a blow from the way [dx], [dz] is parried.
  bool stops(double dx, double dz) {
    if (!isOpen || !_up) return false;
    return wrapAngle(libm.atan2(dx, dz) - fight.gait.trunk).abs() <=
        values.angle;
  }

  // alloc-cold: once per parry
  /// The guard meets a blow that goes along [dx], [dz], of the enemy [by] or of
  /// an arrow.
  void meets(Foe? by, double dx, double dz) {
    final k = values, d = math.max(1e-3, rootOf(dx * dx + dz * dz));
    count++;
    sinceHit = 0;
    fight.did.add('parry');
    fight.impact.parry(by, k);
    if (by == null) return;
    fight.openings.open(by, k.opens, -dx / d, -dz / d, k.push);
    by.isThrown = true;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([since, _press, sinceHit, share])
    ..int_(count)
    ..boolean(_held)
    ..boolean(_up);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    _press = d[1];
    sinceHit = d[2];
    share = d[3];
    count = r.int_();
    _held = r.boolean();
    _up = r.boolean();
  }
}

/// The enemies that stand open. The next swing at one is a critical hit.
final class Openings {
  Openings(this.fight);
  final Fight fight;
  final _foes = <Foe>[], _left = <double>[];

  // alloc-cold: once per parry and dodge
  /// Opens [o] for [seconds] and throws it along [dx], [dz] over [way].
  void open(Foe o, double seconds, double dx, double dz, double way) {
    final i = _foes.indexOf(o);
    if (i < 0) {
      _foes.add(o);
      _left.add(seconds);
    } else {
      _left[i] = math.max(_left[i], seconds);
    }
    o.open(seconds, dx, dz, way);
    fight.enemies.director.rests();
    fight.tells.opened(o);
  }

  /// A swing at [o] began. If it is open, it stays so for [seconds] at least.
  void waits(Foe o, double seconds) {
    final i = _foes.indexOf(o);
    if (i >= 0) _left[i] = math.max(_left[i], seconds);
  }

  /// The seconds for which [o] is open.
  double left(Foe o) {
    final i = _foes.indexOf(o);
    return i < 0 ? 0 : _left[i];
  }

  /// Whether [o] is open. It is closed after that.
  bool take(Foe o) {
    final i = _foes.indexOf(o);
    if (i < 0) return false;
    _foes.removeAt(i);
    _left.removeAt(i);
    return true;
  }

  void update(double dt) {
    for (var i = _foes.length - 1; i >= 0; i--) {
      if ((_left[i] -= dt) > 0 && _foes[i].alive) continue;
      _foes.removeAt(i);
      _left.removeAt(i);
    }
  }

  void snapWrite(SnapWriter w) => w
    ..list(_foes, (o) => w.int_(fight.foes.indexOf(o)))
    ..doubles(_left);

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    final at = <int>[];
    r.listInto(at, r.int_);
    final left = r.doubles();
    _foes.clear();
    _left.clear();
    for (final (n, i) in at.indexed) {
      if (i < 0) continue;
      _foes.add(fight.foes[i]);
      _left.add(left[n]);
    }
  }
}
