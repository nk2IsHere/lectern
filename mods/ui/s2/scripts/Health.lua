-- S2's play screens of Health.lua drawn by the player's widgets: the player's hearts (screen "health", scene ui_health). The shipped
-- Health.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_health.scene")
PrismUI.Open("health")
Agent("health", "ui_health_heart1")
Agent("health", "ui_health_heart2")
Agent("health", "ui_health_heart3")
Agent("health", "ui_health_heart4")
Agent("health", "ui_health_heart5")
Agent("health", "ui_health_heart6")
Agent("health", "ui_health_heart7")
Agent("health", "ui_health_heart8")
Agent("health", "ui_health_heart9")
Agent("health", "ui_health_heart10")
-- The hearts that are left, for a screen of a mod in the place of ours. The player is another agent in another scene.
Callback_OnSetPlayer:Add(function(player)
  if player then
    PrismUI.Bind("health", "player", "hearts", "prop", IsString(player) and player or AgentGetName(player), "Health - Current")
  end
end)
