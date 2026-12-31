// The effects of the scene of a fight, such as smoke and frost.
import 'package:lectern_mod/game.dart' show Agent, Property, SceneAgent;
import 'package:prismarine_snap/prismarine_snap.dart';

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
const _froms = [
  Property('Emitter - Fade Near Start'),
  Property('Emitters - Fade Near Start'),
];
const _gones = [
  Property('Emitter - Fade Near End'),
  Property('Emitters - Fade Near End'),
];
const _sizes = [
  Property('Emitter - Geometry Scale'),
  Property('Emitters - Geometry Scale'),
];
const _biases = [
  Property('Emitter - Geometry Camera Bias'),
  Property('Emitters - Geometry Camera Bias'),
];

/// The effects in the scene of a fight. The fades of the game begin a metre from
/// the camera, and the camera of a fight goes through the smoke of a street.
final class Effects {
  Effects(this.values);
  final EffectValues values;

  /// Those in which the player can stand.
  final _columns = <Agent>[];

  /// The distance that the columns have now, in steps of a tenth of a metre.
  int _now = -1;

  /// All whose values it changed.
  final _changed = <Agent>[];

  // alloc-cold: once per fight and restore
  /// Finds the columns in the [scene].
  void find(List<SceneAgent> scene) {
    _now = -1;
    _columns.clear();
    for (final (:agent, kind: _, skeleton: _) in scene) {
      if (values.behind.any(agent.nameLower.startsWith)) _columns.add(agent);
    }
  }

  // alloc-cold: once per fight
  /// Lets the particles in the [scene] fade near the camera and makes the changes
  /// of the single ones.
  void begin(List<SceneAgent> scene) {
    find(scene);
    for (final (agent: a, kind: _, skeleton: _) in scene) {
      final change = values.change[a.nameLower];
      for (var i = 0; i < _froms.length; i++) {
        final from = a.value(_froms[i]);
        if (from is! num) continue;
        _changed.add(a);
        // An effect that fades from farther away keeps that.
        if (from < values.from) {
          a
            ..setNumber(_froms[i], values.from)
            ..setNumber(_gones[i], values.gone);
        }
        if (change == null) continue;
        a
          ..setNumber(_sizes[i], change.size)
          ..setNumber(_biases[i], -change.back);
      }
    }
  }

  /// Clears the columns up to the player, who is [away] from the camera.
  void update(double away) {
    if (_columns.isEmpty) return;
    final to = ((away + values.after) * 10).round();
    if (to == _now) return;
    _now = to;
    for (var i = 0; i < _columns.length; i++) {
      final a = _columns[i];
      a
        ..setNumber(_froms.first, to / 10 + values.over)
        ..setNumber(_gones.first, to / 10);
    }
  }

  // alloc-cold: once per fight
  /// Takes the changes back.
  void end() {
    for (final a in _changed) {
      for (final all in const [_froms, _gones, _sizes, _biases]) {
        all.forEach(a.clear);
      }
    }
    _changed.clear();
  }

  void snapWrite(SnapWriter w) => w.list(_changed, w.ref);
  void snapRead(SnapReader r) => r.listInto(_changed, r.ref<Agent>);
}
