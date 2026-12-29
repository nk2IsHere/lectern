// The facts of a fight that its screen draws.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show wrapAngle;
import 'values_fight.dart';

/// The screen's name in the UI model.
const fightScreenName = 'fight';

/// Writes the facts of a fight into a UI model. The ages are in seconds by the
/// game's clock and stay at [FightHud.over] once a sign is over.
///
/// | Item | Keys |
/// |---|---|
/// | `aim` | `ready`, the share of the cooldown, `near`, whether an enemy is in the reach, and `hit`, the age of the last hit |
/// | `hand` | `bow`, whether the bow is in the hand, and `draw`, the power of the draw |
/// | `bar` | the share `left` of the stamina, `spent`, the share up to which the bar shows the last use, `tired` and `beat`, the age of that. It is there where the game has no bar of its own |
/// | `signs` | `strength` of the signs of an attack, 0 to 2 |
/// | `draw1` and `draw2` | `right` and `up`, the place of a bow that is drawn in the frame as shares of the way to it, and `close`, 0 to 1 as the arrow leaves |
/// | `crit` | `right` and `up` as above, the place of the last critical hit, and its `age` |
/// | `warn1` and `warn2` | `way`, the angle of an attack from outside the frame, clockwise from ahead in radians, and `age`, the seconds since it began |
final class FightHud {
  final model = UiModel();

  /// The most warnings at once.
  static const warnings = 2;
  static const _names = ['warn1', 'warn2'], _draws = ['draw1', 'draw2'];

  /// The seconds before a shot in which its star shows.
  static const _glint = 0.3;

  /// Half of the angle that the frame shows to each side.
  static const _side = 0.62;

  /// The age of a sign that is over.
  static const over = 1.0;

  double _clock = 0, _hit = over, _crit = over, _beat = 0, _spent = 1;
  int _hits = 0, _criticals = 0;

  /// Goes on with the ages of the signs.
  void _age(Fight f, double dt) {
    double older(double age) => math.min(over, age + dt);
    _hit = f.hits > _hits ? 0 : older(_hit);
    _crit = f.criticals > _criticals ? 0 : older(_crit);
    _hits = f.hits;
    _criticals = f.criticals;
    _beat = f.stamina.tired ? _beat + dt : 0;
    // What was used last goes out of the bar, faster the more it is.
    final left = f.stamina.share, more = _spent - left;
    _spent = math.max(left, _spent - math.max(0.25, more * 4) * dt);
  }

  void show(Fight f, double clock) {
    _age(f, clampDouble(clock - _clock, 0, 0.1));
    _clock = clock;
    model
      ..clock = clock
      ..open(fightScreenName);
    if (f.stamina.values.ownBar) {
      _number('bar', 'left', f.stamina.share);
      _number('bar', 'spent', _spent);
      _number('bar', 'beat', _beat);
      _flag('bar', 'tired', f.stamina.tired);
    }
    _flag('hand', 'bow', f.hands.bowOut);
    _number('hand', 'draw', f.hands.power);
    _number('aim', 'ready', f.attack.sword.ready);
    _number('aim', 'hit', _hit);
    _flag('aim', 'near', f.target != null);
    if (_crit < over && _see(f, 'crit', f.critX, f.critY, f.critZ)) {
      _number('crit', 'age', _crit);
    } else if (model.get(fightScreenName, 'crit', 'age') != null) {
      model.removeItem(fightScreenName, 'crit');
    }
    final signs = f.signs;
    _number('signs', 'strength', signs);
    var n = 0, m = 0;
    for (var i = 0; i < f.foes.length && signs > 0; i++) {
      final foe = f.foes[i], k = foe.values;
      if (!foe.alive || foe.striking < 0) continue;
      // The seconds until the blow or the shot.
      final left = (k.strike - foe.striking) / k.rate;
      if (left < 0) continue;
      final way = wrapAngle(
        f.follow.yaw - libm.atan2(foe.x - f.follow.x, foe.z - f.follow.z),
      );
      if (way.abs() >= _side) {
        if (n == warnings) continue;
        _number(_names[n], 'way', way);
        _number(_names[n], 'age', foe.striking / k.rate);
        n++;
      } else if (k.manner == Manner.shoot && left <= _glint && m < warnings) {
        _draw(f, foe, _draws[m], 1 - left / _glint);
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
