// The effects of the scene of a fight, such as smoke and frost.
import 'package:mcsm_game/mcsm_game.dart';

import 'values.dart';

/// The values of the effects while a fight runs.
final class EffectValues {
  EffectValues(ValueMap v)
    : from = v.number('from', 4.5),
      gone = v.number('gone', 2.2),
      behind = [for (final n in v.texts('behind')) n.toLowerCase()],
      after = v.number('after', 1.2),
      over = v.number('over', 1.5),
      change = {
        for (final k in v.part('change').keys)
          k.toLowerCase(): EffectChange(v.part('change').part(k)),
      } {
    v.check();
  }

  /// The metres from the camera to the far side of a particle from which on it
  /// fades, and those at which it is gone.
  final double from, gone;

  /// The beginnings of the names of effects in which the player can stand, such
  /// as a column of smoke. They are gone up to [after] metres behind the player,
  /// seen from the camera, and whole again [over] metres farther.
  final List<String> behind;
  final double after, over;

  /// The changes of single effects by the lower-case names of their agents.
  final Map<String, EffectChange> change;
}

/// The change of one effect.
final class EffectChange {
  EffectChange(ValueMap v)
    : size = v.number('size', 1),
      back = v.number('back', 0) {
    v.check();
  }

  /// The factor of the size of its particles, and the metres that they lie
  /// farther from the camera.
  final double size, back;
}

/// The keys of an emitter and of a group of emitters.
final _froms = [
  symbolOfLua('Emitter - Fade Near Start'),
  symbolOfLua('Emitters - Fade Near Start'),
];
final _gones = [
  symbolOfLua('Emitter - Fade Near End'),
  symbolOfLua('Emitters - Fade Near End'),
];
final _sizes = [
  symbolOfLua('Emitter - Geometry Scale'),
  symbolOfLua('Emitters - Geometry Scale'),
];
final _biases = [
  symbolOfLua('Emitter - Geometry Camera Bias'),
  symbolOfLua('Emitters - Geometry Camera Bias'),
];

/// The effects in the scene of a fight. The fades of the game begin a metre from
/// the camera, and the camera of a fight goes through the smoke of a street.
final class Effects {
  Effects(this.values);
  final EffectValues values;

  /// Those in which the player can stand.
  final _columns = <GameAgent>[];

  /// The distance that the columns have now, in steps of a tenth of a metre.
  int _now = -1;

  static void _set(GameSession s, GameAgent a, int key, double v) => s.runtime
      .agentTransientSet(a.name, entry: a.data)
      .setLocal(key, 'float', v);

  // alloc-cold: once per fight and restore
  /// Finds the columns in the scene of [player].
  void find(GameAgent player) {
    _now = -1;
    _columns.clear();
    for (final a in player.scene.agents) {
      final name = a.name.toLowerCase();
      if (values.behind.any(name.startsWith)) _columns.add(a);
    }
  }

  // alloc-cold: once per fight
  /// Lets the particles in the scene of [player] fade near the camera and makes
  /// the changes of the single ones.
  void begin(GameSession s, GameAgent player) {
    find(player);
    for (final a in player.scene.agents) {
      final had = s.propsOf(a), change = values.change[a.name.toLowerCase()];
      for (var i = 0; i < _froms.length; i++) {
        final from = had.get(_froms[i])?.value;
        if (from is! num) continue;
        // An effect that fades from farther away keeps that.
        if (from < values.from) {
          _set(s, a, _froms[i], values.from);
          _set(s, a, _gones[i], values.gone);
        }
        if (change == null) continue;
        _set(s, a, _sizes[i], change.size);
        _set(s, a, _biases[i], -change.back);
      }
    }
  }

  /// Clears the columns up to the player, who is [away] from the camera.
  void update(GameSession s, double away) {
    if (_columns.isEmpty) return;
    final to = ((away + values.after) * 10).round();
    if (to == _now) return;
    _now = to;
    for (var i = 0; i < _columns.length; i++) {
      final a = _columns[i];
      if (!a.alive) continue;
      // alloc: the camera went nearer or farther
      _set(s, a, _froms.first, to / 10 + values.over);
      _set(s, a, _gones.first, to / 10);
    }
  }

  // alloc-cold: once per fight
  /// Takes the changes back.
  void end(GameSession s, GameAgent player) {
    for (final a in player.scene.agents) {
      final had = s.propsOf(a);
      for (var i = 0; i < _froms.length; i++) {
        if (had.get(_froms[i]) == null) continue;
        s.runtime.agentTransientSet(a.name, entry: a.data)
          ..remove(_froms[i])
          ..remove(_gones[i])
          ..remove(_sizes[i])
          ..remove(_biases[i]);
      }
    }
  }
}
