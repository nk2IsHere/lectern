-- S2's play screens of CombatPlayer.lua drawn by the player's widgets: the stamina bar and the weapon icon (screen "combat", scene ui_combat). The shipped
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
Agent("combat", "ui_combat_weaponSwapController")
Agent("combat", "ui_combat_weaponSwapMouse")
Agent("combat", "ui_combat_weaponIcon")
-- The game does not have this one. A mod makes it to show a thing on the frame of the icon.
Agent("combat", "ui_combat_weaponItem")
Agent("combat", "ui_combat_staminaBarBackground")
Agent("combat", "ui_combat_staminaBarFill")
Agent("combat", "ui_combat_staminaBarIcon")
Agent("combat", "ui_combat_staminaBarFillSpent")
