-- S1's play screens of CombatPlayer.lua drawn by the player's widgets: the weapon icons and their swap arrows (screen "combat", scene ui_combat). The shipped
-- CombatPlayer.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_combat.scene")
PrismUI.Open("combat")
PrismUI.Bind("combat", "scene", "shown", "scene", "ui_combat.scene")
PrismUI.Set("combat", "scene", "season", "s1")
Agent("combat", "ui_combat_arrowLeft", "ui_combat_arrowLeft")
Agent("combat", "ui_combat_arrowRight", "ui_combat_arrowRight")
Agent("combat", "ui_combat_weaponSwapTouch", "ui_combat_weaponSwapTouch")
Agent("combat", "ui_combat_weaponSwapController", "ui_combat_weaponSwapController")
Agent("combat", "ui_combat_weaponSwapMouse", "ui_combat_weaponSwapMouse")
Text("combat", "ui_combat_weaponIcon", "ui_combat_weaponIcon")
Text("combat", "ui_combat_weaponIcon2", "ui_combat_weaponIcon2")
Agent("combat", "ui_combat_weaponSwapController2", "ui_combat_weaponSwapController2")
Agent("combat", "ui_combat_weaponSwapMouse2", "ui_combat_weaponSwapMouse2")
Agent("combat", "ui_combat_weaponSwapTouch2", "ui_combat_weaponSwapTouch2")
Text("combat", "ui_combat_weaponSwapArrows", "ui_combat_weaponSwapArrows")
