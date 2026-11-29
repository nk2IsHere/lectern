-- S1's play screens of PanicMeter.lua drawn by the player's widgets: the panic meter (screen "panicMeter", scene ui_panicMeter). The shipped
-- PanicMeter.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_panicMeter.scene")
PrismUI.Open("panicMeter")
PrismUI.Set("panicMeter", "scene", "season", "s1")
Agent("panicMeter", "ui_panicMeter_squareGroup01")
Agent("panicMeter", "ui_panicMeter_squareGroup02")
Agent("panicMeter", "ui_panicMeter_squareGroup03")
Agent("panicMeter", "ui_panicMeter_squareGroup04")
Agent("panicMeter", "ui_panicMeter_squareGroup05")
Agent("panicMeter", "ui_panicMeter_squareGroup06")
Agent("panicMeter", "ui_panicMeter_fill")
