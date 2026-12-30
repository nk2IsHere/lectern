// The idles of the game under the steps of those who fight. Many idles have a
// key for the place of their body in the middle of the scene, which counts
// while nothing else moves it.
import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;
import 'package:mcsm_game/mcsm_game.dart';

/// Keeps the idles from the places of the bodies. A weapon keeps the grip that
/// its idle gives it.
final class Idles {
  // alloc-cold: once per session
  /// The bodies of the names for which [fights] is true are the fight's.
  Idles(this.session, this.fights) {
    session.runtime.chorePlayed.add((_, inst) => _still(inst));
  }

  final GameSession session;
  final bool Function(String agent) fights;

  /// The highest priority of an idle.
  static const _highest = -500;

  void _still(ChoreInst inst) {
    if (inst.controller.priority > _highest) return;
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      if (fights(agents[i].sceneAgent)) inst.staysPut = fights;
    }
  }

  // alloc-cold: once per fighter and restore
  /// Looks at the idles that play already.
  void look() => session.runtime.engine.playing.forEach(_still);

  // alloc-cold: once per fight
  /// Gives the idles of [agent] back as they were.
  void free(String agent) {
    for (final inst in session.runtime.engine.playing) {
      if (inst.controller.priority > _highest || inst.staysPut == null) {
        continue;
      }
      if (inst.agents.any((a) => a.sceneAgent == agent)) {
        inst.staysPut = null;
      }
    }
  }
}
