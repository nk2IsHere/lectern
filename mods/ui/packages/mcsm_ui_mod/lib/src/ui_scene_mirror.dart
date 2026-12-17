// The mirror binding of PrismUI: every agent of one hidden UI scene, also
// the agents that its Lua makes while it runs, as one item of a screen each
// (`PrismUI.Bind(screen, item, "", "mirror", scene)`). It only reads.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

import 'ui_agent_binding.dart';

/// Every agent of the scene [scene] that draws a mesh or a text as an item
/// of its own, named as the agent, with the keys of [UiAgentReader].
/// Several scenes may mirror into one screen. An agent that ends loses its
/// item.
final class UiSceneMirror {
  // alloc: the mirror's scene name, made when a mod file loads
  UiSceneMirror(String scene) : _scene = scene.toLowerCase();

  final String _scene;
  // alloc: the mirrored agents, made when a mod file loads
  final _readers = <GameAgent, UiAgentReader?>{};
  GameScene? _found;
  bool _looked = false;

  /// The readers of the scene's live agents in the scene's order, as of
  /// the scenes' liveVersion [_live]. The agents of a scene change only
  /// with a new version.
  // alloc: the mirrored agents in order, made when a mod file loads
  final _list = <UiAgentReader>[];
  int _live = -1;

  /// Writes the scene's agents as [s]'s tick left them to [screen] of [m].
  void read(GameSession s, UiModel m, String screen) {
    if (!_looked) {
      _looked = true;
      _found = s.scenes.scene(_scene);
    }
    final scene = _found;
    final live = s.scenes.liveVersion;
    if (live != _live) {
      _live = live;
      _dropEnded(m, screen);
      _list.clear();
      if (scene != null && scene.active) _listAgents(s, scene);
    }
    if (scene == null || !scene.active) return;
    final list = _list;
    for (var i = 0; i < list.length; i++) {
      final r = list[i];
      r.read(s, m, screen, r.agent.name);
    }
  }

  // alloc-cold: only on a tick that makes or ends an agent.
  void _listAgents(GameSession s, GameScene scene) {
    final agents = scene.agents;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (!a.alive) continue;
      final r = _readers.containsKey(a)
          ? _readers[a]
          // alloc: an agent's reader, made at its first read
          : _readers[a] = UiAgentReader.draws(s, a) ? UiAgentReader(a) : null;
      if (r != null) _list.add(r);
    }
  }

  // alloc-cold: only on a tick that ends an agent of the scene.
  void _dropEnded(UiModel m, String screen) {
    if (_readers.isEmpty) return;
    var ended = false;
    for (final a in _readers.keys) {
      if (!a.alive) {
        ended = true;
        break;
      }
    }
    if (!ended) return;
    _readers.removeWhere((a, r) {
      if (a.alive) return false;
      if (r != null) m.removeItem(screen, a.name);
      return true;
    });
  }
}
