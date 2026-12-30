// What a test asks and changes on the side of the game.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';

final _visible = symbolOfLua('Runtime: Visible');
final _meshes = symbolOfLua('D3D Mesh List'), _mesh = symbolOfLua('D3D Mesh');

/// Whether the frame of [s] has the agent [a].
bool isShown(GameSession s, Agent a) {
  final p = s.propsOf(a.live);
  if (p.get(_visible)?.value == false) return false;
  return switch (p.get(_meshes)?.value) {
    final List<Object?> l when l.isEmpty => p.get(_mesh)?.value != '',
    _ => true,
  };
}

/// Shows the agent [a], or hides it without [on], as a script of the game does.
void show(GameSession s, Agent a, bool on) {
  if (a.hidden == on) s.setVisible(a.live, on);
  s.runtime
      .agentRuntimeSet(a.name, entry: a.data)
      .setLocal(_visible, 'bool', on);
}
