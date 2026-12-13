-- The shipped debug menu of both seasons opens only with the player's developer options. The shipped DebugMenu.lua has
-- run before this file. Every way into the menu calls the global DebugMenu_ToggleButtons, the pad's Back, F1 and the
-- other keys of UI.lua's input map among them [LOCAL S1 DebugMenu.lua, UI.lua]. A press that would close an open menu
-- still closes it.
local PrismUI = ...

local kScene = "ui_debug"

local GameToggleButtons = DebugMenu_ToggleButtons
function DebugMenu_ToggleButtons(event, bForce)
  if not PrismUI.DebugMenuAllowed() and not SceneIsActive(kScene) then
    return
  end
  return GameToggleButtons(event, bForce)
end
