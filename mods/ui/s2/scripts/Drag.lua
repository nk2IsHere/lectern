-- S2's play screens of Drag.lua drawn by the player's widgets: the press-and-hold rings (screen "pressAndHold", scene ui_pressAndHold). The shipped
-- Drag.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_pressAndHold.scene")
PrismUI.Open("pressAndHold")
Agent("pressAndHold", "ui_pressAndHold_defaultRingInner")
Agent("pressAndHold", "ui_pressAndHold_defaultRingOutter")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowLeft")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowRight")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowUp")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowDown")
Agent("pressAndHold", "ui_pressAndHold_defaultMask")
Agent("pressAndHold", "ui_pressAndHold_actionArrowDown")
Agent("pressAndHold", "ui_pressAndHold_actionRingInner")
Agent("pressAndHold", "ui_pressAndHold_actionRingOutter")
Agent("pressAndHold", "ui_pressAndHold_actionArrowLeft")
Agent("pressAndHold", "ui_pressAndHold_actionArrowRight")
Agent("pressAndHold", "ui_pressAndHold_actionArrowUp")
Agent("pressAndHold", "ui_pressAndHold_actionMask")
Agent("pressAndHold", "ui_pressAndHold_actionPrompt")
Agent("pressAndHold", "ui_pressAndHold_defaultFacebutton")
