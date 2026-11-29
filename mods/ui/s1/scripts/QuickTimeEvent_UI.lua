-- S1's play screens of QuickTimeEvent_UI.lua drawn by the player's widgets: the QTE prompts and arrows (screen "qte", scene ui_action). The shipped
-- QuickTimeEvent_UI.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_action.scene")
PrismUI.Open("qte")
PrismUI.Set("qte", "scene", "season", "s1")
Agent("qte", "ui_action_arrowUp")
Agent("qte", "ui_action_arrowDown")
Agent("qte", "ui_action_arrowLeft")
Agent("qte", "ui_action_arrowRight")
Agent("qte", "ui_action_promptDown")
Agent("qte", "ui_action_promptUp")
Agent("qte", "ui_action_promptLeft")
Agent("qte", "ui_action_promptRight")
