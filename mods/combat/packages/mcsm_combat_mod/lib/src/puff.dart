// A puff of smoke of the game: an emitter that a script made and the chore of its
// burst.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';

import 'bridge.dart';
import 'values.dart';

/// The effect of a puff.
final class PuffValues {
  PuffValues(ValueMap v) : prop = v.text('prop'), chore = v.text('chore') {
    v.check();
  }

  /// The property set of the emitter, whose name is that of the agent in the
  /// chore, and the chore of one burst.
  final String prop, chore;

  bool get isEmpty => prop.isEmpty;
}

/// A puff with the values [k] from the emitter [agent].
final class Puff {
  Puff(this.agent, this.k);
  final Agent agent;
  final PuffValues k;

  // alloc-cold: some times in a show
  /// Bursts at [x], [y], [z].
  void bursts(GameSession s, double x, double y, double z) {
    if (!agent.alive) return;
    agent.placeWorld(x, y, z, 0, 0, 0, 1);
    s.game.play(
      k.chore,
      priority: 0,
      roles: {k.prop.split('.').first: agent.name},
    );
  }
}
