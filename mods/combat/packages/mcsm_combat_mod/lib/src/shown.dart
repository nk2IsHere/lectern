// Shows and hides agents as the scripts of the game do.
import 'package:mcsm_game/mcsm_game.dart';

final _visible = symbolOfLua('Runtime: Visible');

/// Whether the frame has the agent [a].
bool isShown(GameSession s, GameAgent a) =>
    !a.hidden && s.propsOf(a).get(_visible)?.value != false;

// alloc-cold: some times in a fight
/// Shows the agent [a], or hides it without [on]. The session has a word for it
/// and the frame reads a property, and both have to change.
void show(GameSession s, GameAgent a, bool on) {
  if (!a.alive) return;
  if (a.hidden == on) s.setVisible(a, on);
  s.runtime
      .agentRuntimeSet(a.name, entry: a.data)
      .setLocal(_visible, 'bool', on);
}
