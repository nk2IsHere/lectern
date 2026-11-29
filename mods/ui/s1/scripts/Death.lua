-- S1's play screens of Death.lua drawn by the player's widgets: the death screen (screen "death", scene ui_death); the frying pan card, which TheEnd adds (screen "fryingPan", scene ui_fryingPan). The shipped
-- Death.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_death.scene")
PrismUI.Open("death")
PrismUI.Set("death", "scene", "season", "s1")
Agent("death", "ui_death_continue")
Agent("death", "ui_death_title")
Agent("death", "ui_death_fillForeground")
PrismUI.Set("death", "ui_death_fillForeground", "shade", 0xFF000000)
Agent("death", "ui_death_background")

PrismUI.Replace("ui_fryingPan.scene")
PrismUI.Open("fryingPan")
PrismUI.Set("fryingPan", "scene", "season", "s1")
Agent("fryingPan", "ui_fryingPan_text")
Agent("fryingPan", "ui_fryingPan_fillBackground")
PrismUI.Set("fryingPan", "ui_fryingPan_fillBackground", "shade", 0xFF000000)
