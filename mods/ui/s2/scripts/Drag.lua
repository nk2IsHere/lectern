-- S2's play screens of Drag.lua drawn by the player's widgets: the press-and-hold rings (screen "pressAndHold", scene ui_pressAndHold). The shipped
-- Drag.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_pressAndHold.scene")
PrismUI.Open("pressAndHold")
PrismUI.Bind("pressAndHold", "scene", "shown", "scene", "ui_pressAndHold.scene")
Agent("pressAndHold", "ui_pressAndHold_defaultRingInner", "ui_pressAndHold_defaultRingInner")
Agent("pressAndHold", "ui_pressAndHold_defaultRingOutter", "ui_pressAndHold_defaultRingOutter")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowLeft", "ui_pressAndHold_defaultArrow")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowRight", "ui_pressAndHold_defaultArrow")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowUp", "ui_pressAndHold_defaultArrow")
Agent("pressAndHold", "ui_pressAndHold_defaultArrowDown", "ui_pressAndHold_defaultArrow")
Agent("pressAndHold", "ui_pressAndHold_defaultMask", "ui_mask")
Agent("pressAndHold", "ui_pressAndHold_actionArrowDown", "ui_pressAndHold_actionArrow")
Agent("pressAndHold", "ui_pressAndHold_actionRingInner", "ui_pressAndHold_actionRingInner")
Agent("pressAndHold", "ui_pressAndHold_actionRingOutter", "ui_pressAndHold_actionRingOutter")
Agent("pressAndHold", "ui_pressAndHold_actionArrowLeft", "ui_pressAndHold_actionArrow")
Agent("pressAndHold", "ui_pressAndHold_actionArrowRight", "ui_pressAndHold_actionArrow")
Agent("pressAndHold", "ui_pressAndHold_actionArrowUp", "ui_pressAndHold_actionArrow")
Agent("pressAndHold", "ui_pressAndHold_actionMask", "ui_mask")
Agent("pressAndHold", "ui_pressAndHold_actionPrompt", "ui_pressAndHold_actionPrompt")
Agent("pressAndHold", "ui_pressAndHold_defaultFacebutton", "ui_pressAndHold_defaultPrompt")
