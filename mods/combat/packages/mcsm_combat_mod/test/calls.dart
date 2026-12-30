// Calls of the mod from a test. The mod can ask the game for something only
// while the game calls it.
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';

/// Runs [body] in a call of the mod of [g], as if a script had called it.
T within<T>(GameSession g, T Function() body) {
  const name = 'Swing';
  final all = (g.extensions.stateOf(combatMod)! as CombatState).part.functions;
  final had = all[name]!;
  late T result;
  (Object, StackTrace)? error;
  all[name] = (_) {
    try {
      result = body();
    } catch (e, stack) {
      error = (e, stack);
    }
    return const [];
  };
  try {
    g.lua.sm.doString('$combatTable.$name()');
  } finally {
    all[name] = had;
  }
  if (error case (final e, final stack)) Error.throwWithStackTrace(e, stack);
  return result;
}

extension FoeInCall on Foe {
  /// Gives the agent its place, after a test has moved the feet.
  void writeIn(GameSession g) => within(g, write);
}
