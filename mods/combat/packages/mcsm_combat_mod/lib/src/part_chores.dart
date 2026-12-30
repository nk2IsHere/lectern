// The chores of the game that play on a part of a body, over the steps of the
// fight.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart' show BodyPart, Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

/// The upper body.
const _trunk = {'AG_BodyUpper': 1.0};

/// All of a body but its root, thus the clip neither lifts nor turns the body.
const _rooted = {'AG_BodyUpper': 1.0, 'AG_BodyLower': 1.0};

/// The chores on parts of the bodies of a fight.
final class PartChores {
  final _chores = <Controller>[], _agents = <String>[], _legs = <bool>[];

  // alloc-cold: once per swing, attack and hit
  /// Lets the chore of [c] reach the upper body of [a] alone, or also its
  /// [legs].
  void play(GameSession s, Controller c, Agent a, {bool legs = false}) {
    for (var i = _chores.length - 1; i >= 0; i--) {
      if (!_chores[i].finished) continue;
      _chores.removeAt(i);
      _agents.removeAt(i);
      _legs.removeAt(i);
    }
    _chores.add(c);
    _agents.add(a.name);
    _legs.add(legs);
    _set(s, _chores.length - 1);
  }

  // alloc-cold: once per restore
  /// Sets the parts again, as a snapshot of the engine does not hold them.
  void again(GameSession s) {
    for (var i = 0; i < _chores.length; i++) {
      _set(s, i);
    }
  }

  void _set(GameSession s, int at) {
    final agent = _agents[at];
    for (final i in s.runtime.engine.playing) {
      if (!identical(i.controller, _chores[at])) continue;
      // The weapon is an agent of the chore too, and its grip is a mover.
      i
        ..part = BodyPart(agent, _legs[at] ? _rooted : _trunk)
        ..staysPut = (a) => a == agent;
    }
  }

  void snapWrite(SnapWriter w) => w
    ..list(_chores, w.ref)
    ..strs(_agents)
    ..list(_legs, w.boolean);

  void snapRead(SnapReader r) {
    r.listInto(_chores, r.ref<Controller>);
    _agents
      ..clear()
      ..addAll(r.strs());
    r.listInto(_legs, r.boolean);
  }
}
