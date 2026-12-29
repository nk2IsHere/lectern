// The effects of the scene of a fight, such as smoke and frost.
import 'package:mcsm_game/mcsm_game.dart';

import 'values.dart';

/// The values of the effects while a fight runs.
final class EffectValues {
  EffectValues(ValueMap v)
    : from = v.number('from', 4.5),
      gone = v.number('gone', 2.2),
      change = {
        for (final k in v.part('change').keys)
          k.toLowerCase(): EffectChange(v.part('change').part(k)),
      } {
    v.check();
  }

  /// The metres from the camera to the far side of a particle from which on it
  /// fades, and those at which it is gone.
  final double from, gone;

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

// alloc-cold: once per fight
/// Lets the particles in the scene of [player] fade near the camera and makes
/// the single changes of [values]. The fades of the game begin a metre from the
/// camera, and the camera of a fight goes through the smoke of a street.
void thinEffects(GameSession s, GameAgent player, EffectValues values) {
  for (final a in player.scene.agents) {
    final had = s.propsOf(a), change = values.change[a.name.toLowerCase()];
    for (var i = 0; i < _froms.length; i++) {
      final from = had.get(_froms[i])?.value;
      if (from is! num) continue;
      final own = s.runtime.agentTransientSet(a.name, entry: a.data);
      // An effect that fades from farther away keeps that.
      if (from < values.from) {
        own
          ..setLocal(_froms[i], 'float', values.from)
          ..setLocal(_gones[i], 'float', values.gone);
      }
      if (change == null) continue;
      own
        ..setLocal(_sizes[i], 'float', change.size)
        ..setLocal(_biases[i], 'float', -change.back);
    }
  }
}

// alloc-cold: once per fight
/// Takes the changes of [thinEffects] back.
void restoreEffects(GameSession s, GameAgent player) {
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
