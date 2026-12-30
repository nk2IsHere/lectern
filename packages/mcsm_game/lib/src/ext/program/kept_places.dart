// The agents that a mod moves and that keep their place against the idles of
// the game. Many idles have a key for the place of their body in the middle of
// the scene, which counts while nothing else moves it.
import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;

import '../../session/session.dart';

final class KeptPlaces {
  KeptPlaces(this._session);
  final GameSession _session;

  final _names = <String>{};
  bool _listens = false;

  /// The highest priority of an idle.
  static const _highest = -500;

  // alloc-cold: once per agent that a mod takes over
  /// Keeps the agent [name] where it is, or lets go of it without [on].
  void keep(String name, bool on) {
    if (!on) {
      _names.remove(name);
      return;
    }
    if (!_names.add(name)) return;
    if (!_listens) {
      _listens = true;
      _session.runtime.chorePlayed.add((_, inst) => _look(inst));
    }
    lookAtAll();
  }

  /// Looks at the chores that play already, such as after a restore.
  void lookAtAll() => _session.runtime.engine.playing.forEach(_look);

  void _look(ChoreInst inst) {
    if (_names.isEmpty || inst.controller.priority > _highest) return;
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      // A weapon keeps the grip that its idle gives it.
      if (_names.contains(agents[i].sceneAgent)) {
        inst.staysPut = _names.contains;
      }
    }
  }

  void clear() => _names.clear();

  List<String> get names => [..._names];
}
