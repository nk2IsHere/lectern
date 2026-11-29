-- S1's play screens of Struggle.lua drawn by the player's widgets: the struggle's mash button, finishing buttons and meter (screen "struggle", scene ui_struggle). The shipped
-- Struggle.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_struggle.scene")
PrismUI.Open("struggle")
PrismUI.Set("struggle", "scene", "season", "s1")
Agent("struggle", "ui_struggle_mashProgressFill")
Agent("struggle", "ui_struggle_pointer")
Agent("struggle", "ui_struggle_buttonMash")
Agent("struggle", "ui_struggle_buttonFinishY")
Agent("struggle", "ui_struggle_buttonFinishX")
Agent("struggle", "ui_struggle_buttonFinishB")
Agent("struggle", "ui_struggle_swipe")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill1", "chore", "ui_struggle_mashprogressfill.chore")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill2", "chore", "ui_struggle_mashprogressfillkeyboard.chore")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill3", "chore", "ui_struggle_mashprogressfilltouch.chore")
