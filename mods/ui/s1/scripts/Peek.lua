-- S1's play screens of Peek.lua drawn by the player's widgets: the peek arrows (screen "peek", scene ui_peek). The shipped
-- Peek.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_peek.scene")
PrismUI.Open("peek")
PrismUI.Set("peek", "scene", "season", "s1")
Agent("peek", "ui_peek_arrow1")
Agent("peek", "ui_peek_arrow2")
Agent("peek", "ui_peek_arrow3")
Agent("peek", "ui_peek_arrow4")
