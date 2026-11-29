// The cut chore that ends the shown scene, and its time left. It is not
// game state, and a snapshot's restore starts without one.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_flow/mcsm_flow.dart';

import '../lua/objects.dart';
import '../session/session_flow_host.dart';

/// The Exchange chore whose end ends the shown scene. One kind is an
/// Exchange whose chain goes on only through Script nodes, one of which
/// swaps or ends the scene, as the recap's last cut in
/// env_orderHallTreasureRoom_intro is followed by `Game_SwapScene`. The
/// other kind is the last Exchange of a dialog run whose Start node has
/// `Game - Load Script On End`. Game.lua's OnStartNode starts a thread
/// that waits for that run and then swaps or ends the scene.
final class SceneEndCut {
  /// The top-level runs whose Start node loads a scene at their end, the
  /// newest few.
  final _loadsOnEnd = <int>{};
  Controller? _cut;

  /// The cut's chore file, for logs.
  String? file;

  void startBegan(FlowDoc dlg, StartNode node, int instance) {
    final script = node.props.user?[_loadScriptKey]?.value;
    if (script is! String || script.isEmpty) return;
    // alloc-cold: once per dialog run that loads a scene at its end.
    _loadsOnEnd.add(instance);
    if (_loadsOnEnd.length > 16) _loadsOnEnd.remove(_loadsOnEnd.first);
  }

  void exchangePlayed(
    FlowDoc dlg,
    ExchangeNode node,
    int instance,
    FlowController controller, {
    required bool last,
  }) {
    if (controller is! ExchangeController) return;
    var scriptsOnly = true, swaps = false;
    for (var link = node.next; !link.isNull;) {
      final n = dlg.node(link.id);
      if (n is! ScriptNode) {
        scriptsOnly = false;
        break;
      }
      if (_endsScene.hasMatch(n.script)) {
        swaps = true;
        break;
      }
      link = n.next;
    }
    final endsRun = scriptsOnly && last && _loadsOnEnd.contains(instance);
    if (!swaps && !endsRun) return;
    _cut = controller.controller;
    file = node.chore.file;
  }

  /// Seconds of game time until the cut ends, or -1 when none plays or its
  /// end is not known (paused, looping, stopped time).
  double get endsIn {
    final c = _cut;
    if (c == null) return -1;
    if (c.finished || !c.playing) {
      _cut = null;
      return -1;
    }
    final rate = c.timeScale * c.sceneScale;
    if (c.paused || c.looping || rate <= 0) return -1;
    final left = c.length - c.time;
    return left <= 0 ? 0 : left / rate;
  }
}

final _loadScriptKey = symbolOfLua('Game - Load Script On End');

/// A call of Game.lua's scene end in a Script node.
final _endsScene = RegExp(r'Game_(SwapScene|EndScene|EndEpisode)\s*\(');
