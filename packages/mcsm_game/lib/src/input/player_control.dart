// The moments at which the game waits for the person, for a run ahead
// without drawing.
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction, luaNextId;

import '../session/session.dart';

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
      final out = lua.sm.pcallMain(fn, const []);
      return out.isNotEmpty && out[0] == true;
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

  /// Presses the first answer that the game's dialog menu shows, as its button
  /// does. Returns false while the menu is not up. The call belongs to the
  /// run's recording.
  bool takeFirstAnswer() {
    controls.onAnswer?.call();
    return lua.sm.doString(_firstAnswer).firstOrNull == 'true';
  }
}

/// Both seasons' menus map the shown buttons to the answers and take one by its
/// button while the dialog mode is on. With two answers these are the buttons 2
/// and 3 [SRC GameDialog.lua, DialogChoices.lua Dialog_ActivateChoice]. A thread
/// of its own, since the menu waits there for a line to end.
const _firstAnswer = '''
if Game_GetMode() ~= eModeDialog then return "" end
local kinds = {"controller"}
if Input_UseTouch() then kinds = {"touch", "mouse"}
elseif Input_UseCursor() then kinds = {"mouse", "touch"} end
for _, kind in ipairs(kinds) do
  for i = 1, 4 do
    local button = AgentFind("ui_dialog_" .. kind .. i)
    if button and not AgentIsHidden(button) then
      ThreadStart(Dialog_ActivateChoice, i)
      return "true"
    end
  end
end
return ""''';
