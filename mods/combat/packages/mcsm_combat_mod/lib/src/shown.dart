// Shows and hides agents as the scripts of the game do.
import 'package:mcsm_game/mcsm_game.dart';

final _visible = symbolOfLua('Runtime: Visible');
final _groups = symbolOfLua('Render Lighting Groups');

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

// alloc-cold: once per thing and fight
/// Lets the lights of [like] reach the thing [a] that a script made. In the first
/// season each light has groups, and a thing without one is as bright by night
/// as by day.
void lightAs(GameSession s, GameAgent like, GameAgent a) {
  final v = s.propsOf(like).get(_groups);
  if (v == null) return;
  s.runtime
      .agentTransientSet(a.name, entry: a.data)
      .setLocal(_groups, v.type, v.value);
}
