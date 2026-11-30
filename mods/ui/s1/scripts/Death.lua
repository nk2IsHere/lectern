-- S1's play screens of Death.lua drawn by the player's widgets: the death screen (screen "death", scene ui_death); the frying pan card, which TheEnd adds (screen "fryingPan", scene ui_fryingPan). The shipped
-- Death.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_death.scene")
PrismUI.Open("death")
PrismUI.Bind("death", "scene", "shown", "scene", "ui_death.scene")
PrismUI.Set("death", "scene", "season", "s1")
Text("death", "ui_death_continue")
Text("death", "ui_death_title")
Agent("death", "ui_death_fillForeground", "color_FFFFFF")
PrismUI.Set("death", "ui_death_fillForeground", "shade", 0xFF000000)
Agent("death", "ui_death_background", "ui_death_background")

PrismUI.Replace("ui_fryingPan.scene")
PrismUI.Open("fryingPan")
PrismUI.Bind("fryingPan", "scene", "shown", "scene", "ui_fryingPan.scene")
PrismUI.Set("fryingPan", "scene", "season", "s1")
Text("fryingPan", "ui_fryingPan_text")
Agent("fryingPan", "ui_fryingPan_fillBackground", "color_FFFFFF")
PrismUI.Set("fryingPan", "ui_fryingPan_fillBackground", "shade", 0xFF000000)
