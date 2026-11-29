-- S1's play screens of CombatPlayer.lua drawn by the player's widgets: the weapon icons and their swap arrows (screen "combat", scene ui_combat). The shipped
-- CombatPlayer.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_combat.scene")
PrismUI.Open("combat")
PrismUI.Set("combat", "scene", "season", "s1")
Agent("combat", "ui_combat_arrowLeft")
Agent("combat", "ui_combat_arrowRight")
Agent("combat", "ui_combat_weaponSwapTouch")
Agent("combat", "ui_combat_weaponSwapController")
Agent("combat", "ui_combat_weaponSwapMouse")
Agent("combat", "ui_combat_weaponIcon")
Agent("combat", "ui_combat_weaponIcon2")
Agent("combat", "ui_combat_weaponSwapController2")
Agent("combat", "ui_combat_weaponSwapMouse2")
Agent("combat", "ui_combat_weaponSwapTouch2")
Agent("combat", "ui_combat_weaponSwapArrows")
