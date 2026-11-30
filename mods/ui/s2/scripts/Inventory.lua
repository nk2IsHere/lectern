-- S2's play screens of Inventory.lua drawn by the player's widgets: the inventory (screen "inventory", scene ui_inventory). The shipped
-- Inventory.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_inventory.scene")
PrismUI.Open("inventory")
PrismUI.Bind("inventory", "scene", "shown", "scene", "ui_inventory.scene")
Text("inventory", "ui_inventory_icon1", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon2", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon3", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon4", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon5", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon6", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon7", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_text")
Agent("inventory", "ui_inventory_hintInput", "ui_inventory_hintInputConsole")
Text("inventory", "ui_inventory_icon8", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon9", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_icon10", "ui_inventory_cell", "ui_inventory_icon", "ui_inventory_numberBackground", "ui_inventory_cellSelected")
Text("inventory", "ui_inventory_moreButton", "ui_inventory_moreButton")
