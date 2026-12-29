// The facts of a fight that its screen draws.
import 'dart:math' as math;

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show wrapAngle;
import 'values_fight.dart';

/// The screen's name in the UI model.
const fightScreenName = 'fight';

/// Writes the facts of a fight into a UI model.
///
/// | Item | Keys |
/// |---|---|
/// | `player` | `hearts` that are left, the `most` that there can be, the share `stamina` that is left and `tired` |
/// | `aim` | `ready`, the share of the cooldown, `near`, whether an enemy is in the reach, and `hit`, the count of the hits |
/// | `draw1` to `draw4` | `right` and `up`, the place of a bow that is drawn in the frame as shares of the way to it, and `close`, 0 to 1 as the arrow leaves |
/// | `crit` | `right` and `up` as above, the place of the last critical hit, and `count` of them |
/// | `warn1` to `warn4` | `way`, the angle of an attack from outside the frame, clockwise from ahead in radians, and `close`, 0 to 1 as its hit comes nearer |
final class FightHud {
  final model = UiModel();

  /// The most warnings at once.
  static const warnings = 4;
  static const _names = ['warn1', 'warn2', 'warn3', 'warn4'];
  static const _draws = ['draw1', 'draw2', 'draw3', 'draw4'];

  /// Half of the angle that the frame shows to each side.
  static const _side = 0.62;

  void show(Fight f, double clock) {
    model
      ..clock = clock
      ..open(fightScreenName);
    _number('player', 'hearts', f.hearts);
    _number('player', 'most', f.most);
    _number('player', 'stamina', f.stamina.share);
    _flag('player', 'tired', f.stamina.tired);
    _number('aim', 'ready', f.attack.sword.ready);
    _number('aim', 'hit', f.hits + 0.0);
    _flag('aim', 'near', f.target != null);
    if (f.criticals > 0 && _see(f, 'crit', f.critX, f.critY, f.critZ)) {
      _number('crit', 'count', f.criticals + 0.0);
    }
    var n = 0, m = 0;
    for (var i = 0; i < f.foes.length; i++) {
      final foe = f.foes[i];
      if (!foe.alive || foe.striking < 0) continue;
      final shoots = foe.values.manner == Manner.shoot;
      final t = foe.striking / foe.values.strike;
      if (t > (shoots ? 1.5 : 1.2)) continue;
      final way = wrapAngle(
        f.follow.yaw - libm.atan2(foe.x - f.follow.x, foe.z - f.follow.z),
      );
      if (way.abs() >= _side) {
        if (n == warnings) continue;
        _number(_names[n], 'way', way);
        _number(_names[n], 'close', math.min(1, t));
        n++;
      } else if (shoots && t <= 1.1 && m < warnings) {
        _draw(f, foe, _draws[m], math.min(1, t));
        m++;
      }
    }
    _drop(_names, 'way', n);
    _drop(_draws, 'right', m);
  }

  /// Notes where the frame shows the bow of [foe].
  void _draw(Fight f, Foe foe, String item, double close) {
    final to = foe.gait.trunk;
    final x = foe.x + libm.sin(to) * 0.45, z = foe.z + libm.cos(to) * 0.45;
    if (_see(f, item, x, foe.y + 1.35, z)) _number(item, 'close', close);
  }

  /// Notes where the frame shows the place [x], [y], [z]. False for one behind
  /// the camera.
  bool _see(Fight f, String item, double x, double y, double z) {
    final c = f.follow, dx = x - c.x, dy = y - c.y, dz = z - c.z;
    final sy = libm.sin(c.yaw), cy = libm.cos(c.yaw);
    final sp = libm.sin(c.tilt), cp = libm.cos(c.tilt);
    // The right side is -x for a view along +z, and a tilt looks down.
    final ahead = dx * sy + dz * cy, right = dz * sy - dx * cy;
    final depth = ahead * cp - dy * sp, up = ahead * sp + dy * cp;
    if (depth < 0.5) return false;
    _number(item, 'right', right / depth);
    _number(item, 'up', up / depth);
    return true;
  }

  void _drop(List<String> names, String key, int from) {
    for (var i = from; i < warnings; i++) {
      if (model.get(fightScreenName, names[i], key) == null) return;
      model.removeItem(fightScreenName, names[i]);
    }
  }

  void hide(double clock) {
    model
      ..clock = clock
      ..close(fightScreenName);
  }

  void _flag(String item, String key, bool v) {
    if (model.get(fightScreenName, item, key) == v) return;
    model.set(fightScreenName, item, key, v);
  }

  /// Sets a number. It is boxed only when it changed.
  void _number(String item, String key, double v) {
    final now = model.get(fightScreenName, item, key);
    if (now is double && now == v) return;
    // alloc: a changed number only
    model.set(fightScreenName, item, key, v);
  }
}
