-- S2's play screens of Crafting.lua drawn by the player's widgets: the crafting table and its recipe book (screen "crafting", scene ui_crafting). The shipped
-- Crafting.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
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

PrismUI.Replace("ui_crafting.scene")
PrismUI.Open("crafting")
PrismUI.Bind("crafting", "scene", "shown", "scene", "ui_crafting.scene")
Text("crafting", "ui_main_legendCrafting")
Text("crafting", "ui_crafting_cursor", "ui_crafting_cursor", "ui_inventory_numberBackground")
Agent("crafting", "ui_crafting_recipe", "ui_crafting_recipeBook", "ui_crafting_recipeBackground", "ui_crafting_recipeHolder1")
Agent("crafting", "ui_crafting_recipeArrow_right", "ui_crafting_recipeArrow")
Agent("crafting", "ui_crafting_recipeArrow_left", "ui_crafting_recipeArrow")
Text("crafting", "ui_crafting_recipeHeader")
Text("crafting", "ui_crafting_recipeButton", "ui_crafting_recipeButton")
Text("crafting", "ui_crafting_recipeArrowTouchLeft", "ui_crafting_recipeArrowTouchLeft")
Text("crafting", "ui_crafting_recipeArrowTouchRight", "ui_crafting_recipeArrowTouchRight")
Text("crafting", "ui_crafting_promptConfirm", "ui_crafting_promptConfirm_touch", "ui_crafting_promptConfirm", "ui_crafting_promptIcon")
Text("crafting", "ui_crafting_backOutButton", "ui_crafting_exitButton")
Text("crafting", "ui_main_legendFreebuild")
Agent("crafting", "ui_crafting_recipeOverlay", "ui_fill")
Text("crafting", "ui_crafting_exitRecipeButton", "ui_crafting_exitButton")
Agent("crafting", "ui_crafting_objConfirm", "obj_pickaxeDiamondA")
Text("crafting", "ui_crafting_confirmButton", "ui_crafting_confirmButton")
Text("crafting", "ui_main_legendCraftingRecipes")
