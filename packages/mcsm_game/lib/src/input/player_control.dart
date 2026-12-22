// The moments at which the game waits for the person, for a run ahead
// without drawing.
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction, luaNextId;

import '../session/session.dart';

// alloc-cold: once per frame of a fast-forward.
extension PlayerControl on GameSession {
  /// The person walks, fights or crafts. Both seasons' Game.lua answers it
  /// by its mode, such as Navigate and not Cutscene, Dialog or QTE
  /// [SRC Game.lua Game_IsPlayMode].
  bool get playerHasControl {
    final fn = lua.vm.globals.get('Game_IsPlayMode');
    if (fn is! LuaFunction) return false;
    // The ids of the game's next Lua objects stay as they are, since a
    // replay of the run does not ask.
    final next = luaNextId;
    try {
      return lua.sm.pcallMain(fn, const []).firstOrNull == true;
    } finally {
      luaNextId = next;
    }
  }

  /// A dialog has a choice that the person can take.
  bool get choiceOpen {
    for (final (_, inst) in dlg.instances) {
      for (final reg in inst.ctx.choices.values) {
        if (reg.choices.any((c) => c.conditions.hasInput)) return true;
      }
    }
    return false;
  }
}
