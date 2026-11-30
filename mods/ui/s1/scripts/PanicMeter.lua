-- S1's play screens of PanicMeter.lua drawn by the player's widgets: the panic meter (screen "panicMeter", scene ui_panicMeter). The shipped
-- PanicMeter.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen: whether it draws, its place, size, roll and alpha, its mesh and draw order, and the
-- texture each of its listed texture instances draws with now, and its colour.
local function Agent(screen, name, ...)
  PrismUI.Bind(screen, name, "shown", "shown", name)
  PrismUI.Bind(screen, name, "x", "place", name, nil, 1)
  PrismUI.Bind(screen, name, "y", "place", name, nil, 2)
  PrismUI.Bind(screen, name, "sx", "place", name, nil, 3)
  PrismUI.Bind(screen, name, "sy", "place", name, nil, 4)
  PrismUI.Bind(screen, name, "roll", "place", name, nil, 5)
  PrismUI.Bind(screen, name, "alpha", "place", name, nil, 6)
  PrismUI.Bind(screen, name, "mesh", "prop", name, "D3D Mesh")
  PrismUI.Bind(screen, name, "layer", "prop", name, "Render Layer")
  PrismUI.Bind(screen, name, "tint", "color", name, "Render Diffuse Color")
  for i = 1, select("#", ...) do
    local texture = select(i, ...)
    PrismUI.Bind(screen, name, "tex." .. texture, "texture", name, texture)
  end
end

-- One text agent: its text, scale, font and colour as well.
local function Text(screen, name, ...)
  Agent(screen, name, ...)
  PrismUI.Bind(screen, name, "text", "text", name)
  PrismUI.Bind(screen, name, "textScale", "prop", name, "Text Scale")
  PrismUI.Bind(screen, name, "font", "prop", name, "Text Font")
  PrismUI.Bind(screen, name, "textColor", "color", name, "Text Color")
end

PrismUI.Replace("ui_panicMeter.scene")
PrismUI.Open("panicMeter")
PrismUI.Bind("panicMeter", "scene", "shown", "scene", "ui_panicMeter.scene")
PrismUI.Set("panicMeter", "scene", "season", "s1")
Agent("panicMeter", "ui_panicMeter_squareGroup01", "ui_panicMeter_square01")
Agent("panicMeter", "ui_panicMeter_squareGroup02", "ui_panicMeter_square02")
Agent("panicMeter", "ui_panicMeter_squareGroup03", "ui_panicMeter_square03")
Agent("panicMeter", "ui_panicMeter_squareGroup04", "ui_panicMeter_square04")
Agent("panicMeter", "ui_panicMeter_squareGroup05", "ui_panicMeter_square05")
Agent("panicMeter", "ui_panicMeter_squareGroup06", "ui_panicMeter_square06")
Agent("panicMeter", "ui_panicMeter_fill", "color_FFFFFF")
