// The soft pull of the camera to the enemy that the player fights. It turns by a
// part of the way alone, and the player's hand always wins.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show easeShare;
import 'values.dart';

/// The values of the pull.
final class PullValues {
  PullValues(ValueMap v)
    : mouse = v.number('mouse', 0.25),
      stick = v.number('stick', 0.5),
      strong = v.number('strong', 1.7),
      waits = v.number('waits', 0.33),
      speed = v.angle('speed', 50),
      most = v.angle('most', 25),
      from = v.angle('from', 10),
      to = v.angle('to', 75),
      holds = v.number('holds', 1.2),
      rest = v.number('rest', 0.4),
      time = v.number('time', 0.35) {
    v.check();
  }

  /// The part of the angle to the goal, for a look by the mouse and by the
  /// stick, the factor of the setting Strong and that of an enemy that only has
  /// its turn.
  final double mouse, stick, strong, waits;

  /// The highest speed, the most in one swing, and the angles from the middle of
  /// the frame between which a goal counts.
  final double speed, most, from, to;

  /// The seconds for which an enemy that was hit stays the goal, those until the
  /// pull comes back after the hand of the player rests, and the time of its
  /// movement.
  final double holds, rest, time;
}

/// The pull of one fight.
final class Pull {
  Pull(this.values, String help)
    : strength = switch (help.toLowerCase()) {
        'off' => 0,
        'strong' => values.strong,
        _ => 1,
      };
  final PullValues values;

  /// The factor of the player's setting, 0 for none.
  final double strength;

  /// The angle that is left to turn and the speed of the turn.
  double _left = 0, _speed = 0;

  /// The seconds since the player's hand moved the look, and whether a goal
  /// waits for the hand to rest.
  double _hand = 9;
  bool _waits = false;

  /// Whether it turns now.
  bool get turns => _left != 0;

  /// The player's hand moved the look, and the pull is gone.
  void yields() {
    _left = _speed = _hand = 0;
    _waits = true;
  }

  /// A goal shows at the angle [off] from the middle, to the left, with the
  /// share [part] of the pull. [pad] is a look by the stick.
  void to(double off, {required bool pad, double part = 1}) {
    if (_hand < values.rest) {
      _waits = true;
      return;
    }
    final k = values, a = off.abs();
    if (a < k.from || a > k.to) return;
    final way = a * (pad ? k.stick : k.mouse) * strength * part;
    _left = math.min(way, k.most) * off.sign;
  }

  /// Whether the hand rests again and the goal of now counts from here on.
  bool get wakes {
    if (!_waits || _hand < values.rest) return false;
    _waits = false;
    return true;
  }

  /// Goes on by [dt] seconds and returns the turn of the look to the left.
  double update(double dt) {
    _hand = math.min(9, _hand + dt);
    if (_left == 0) return 0;
    // The speed that ends at the goal, reached softly.
    final k = values, want = clampDouble(_left / k.time * 2, -k.speed, k.speed);
    _speed += (want - _speed) * easeShare(dt, k.time / 4);
    var step = _speed * dt;
    if (step.abs() >= _left.abs() || _left.abs() < 0.002) {
      step = _left;
      _speed = 0;
    }
    _left -= step;
    return step;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([_left, _speed, _hand])
    ..boolean(_waits);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _left = d[0];
    _speed = d[1];
    _hand = d[2];
    _waits = r.boolean();
  }
}
