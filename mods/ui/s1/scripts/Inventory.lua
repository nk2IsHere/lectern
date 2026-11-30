-- S1's play screens of Inventory.lua drawn by the player's widgets: the inventory (screen "inventory", scene ui_inventory). The shipped
-- Inventory.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_inventory.scene")
PrismUI.Open("inventory")
PrismUI.Set("inventory", "scene", "season", "s1")
Agent("inventory", "ui_inventory_icon1")
Agent("inventory", "ui_inventory_icon2")
Agent("inventory", "ui_inventory_icon3")
Agent("inventory", "ui_inventory_icon4")
Agent("inventory", "ui_inventory_icon5")
Agent("inventory", "ui_inventory_icon6")
Agent("inventory", "ui_inventory_icon7")
Agent("inventory", "ui_inventory_text")
Agent("inventory", "ui_inventory_hintInput")
Agent("inventory", "ui_inventory_icon8")
Agent("inventory", "ui_inventory_icon9")
Agent("inventory", "ui_inventory_icon10")

-- S1 shows a cell's selected frame and its count's background by "<texture> - Visible" keys on the cell, which the select
-- chores and the item count set. The screen draws S2's parts of those textures only while they are on.
for i = 1, 10 do
  local name = "ui_inventory_icon" .. i
  for _, texture in ipairs({"ui_inventory_cellSelected", "ui_inventory_numberBackground"}) do
    PrismUI.Bind("inventory", name, "tex." .. texture, "prop", name, texture .. " - Visible")
  end
end
