-- S1's play screens of Health.lua drawn by the player's widgets: the player's hearts (screen "health", scene ui_health); Ep108's air bubbles, which a flow adds (screen "airBubbles", scene ui_airBubbles); Ep107's Harper VR screen, which BadlandsTownExcavated adds (screen "harperVR", scene ui_harperVR). The shipped
-- Health.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_health.scene")
PrismUI.Open("health")
PrismUI.Bind("health", "scene", "shown", "scene", "ui_health.scene")
PrismUI.Set("health", "scene", "season", "s1")
Agent("health", "ui_health_heart1", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart2", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart3", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart4", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart5", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart6", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart7", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart8", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart9", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")
Agent("health", "ui_health_heart10", "ui_heartBackground", "ui_heartOutline", "ui_heartFull")

PrismUI.Replace("ui_airBubbles.scene")
PrismUI.Open("airBubbles")
PrismUI.Bind("airBubbles", "scene", "shown", "scene", "ui_airBubbles.scene")
PrismUI.Set("airBubbles", "scene", "season", "s1")
Agent("airBubbles", "ui_airBubble01")
Agent("airBubbles", "ui_airBubble02")
Agent("airBubbles", "ui_airBubble03")
Agent("airBubbles", "ui_airBubble04")
Agent("airBubbles", "ui_airBubble05")
Agent("airBubbles", "ui_airBubble06")
Agent("airBubbles", "ui_airBubble07")
Agent("airBubbles", "ui_airBubble08")
Agent("airBubbles", "ui_airBubble09")
Agent("airBubbles", "ui_airBubble10")

PrismUI.Replace("ui_harperVR.scene")
PrismUI.Open("harperVR")
PrismUI.Bind("harperVR", "scene", "shown", "scene", "ui_harperVR.scene")
PrismUI.Set("harperVR", "scene", "season", "s1")
Agent("harperVR", "ui_harperVR_squareGroup01")
Agent("harperVR", "ui_harperVR_squareGroup02")
Agent("harperVR", "ui_harperVR_squareGroup03")
Agent("harperVR", "ui_harperVR_squareGroup04")
Agent("harperVR", "ui_harperVR_squareGroup05")
Agent("harperVR", "ui_harperVR_squareGroup06")
Agent("harperVR", "ui_harperVR_fill")
Text("harperVR", "ui_harperVR_consoleText")
Text("harperVR", "ui_harperVR_versionText")
