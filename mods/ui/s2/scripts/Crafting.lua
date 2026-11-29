-- S2's play screens of Crafting.lua drawn by the player's widgets: the crafting table and its recipe book (screen "crafting", scene ui_crafting). The shipped
-- Crafting.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_crafting.scene")
PrismUI.Open("crafting")
Agent("crafting", "ui_main_legendCrafting")
Agent("crafting", "ui_crafting_cursor")
Agent("crafting", "ui_crafting_recipe")
Agent("crafting", "ui_crafting_recipeArrow_right")
Agent("crafting", "ui_crafting_recipeArrow_left")
Agent("crafting", "ui_crafting_recipeHeader")
Agent("crafting", "ui_crafting_recipeButton")
Agent("crafting", "ui_crafting_recipeArrowTouchLeft")
Agent("crafting", "ui_crafting_recipeArrowTouchRight")
Agent("crafting", "ui_crafting_promptConfirm")
Agent("crafting", "ui_crafting_backOutButton")
Agent("crafting", "ui_main_legendFreebuild")
Agent("crafting", "ui_crafting_recipeOverlay")
Agent("crafting", "ui_crafting_exitRecipeButton")
Agent("crafting", "ui_crafting_objConfirm")
Agent("crafting", "ui_crafting_confirmButton")
Agent("crafting", "ui_main_legendCraftingRecipes")
