// A number of an agent for the time of a fight.
import 'package:mcsm_game/mcsm_game.dart';

/// Sets the property [key] of the agent [a] itself to the number [v].
void setFloat(GameSession s, GameAgent a, int key, double v) {
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  // alloc: a number that changed, in the frames in which it does
  own.setLocal(key, 'float', v);
}
