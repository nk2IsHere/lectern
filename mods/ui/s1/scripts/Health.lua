-- S1's play screens of Health.lua drawn by the player's widgets: the player's hearts (screen "health", scene ui_health); Ep108's air bubbles, which a flow adds (screen "airBubbles", scene ui_airBubbles); Ep107's Harper VR screen, which BadlandsTownExcavated adds (screen "harperVR", scene ui_harperVR). The shipped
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
PrismUI.Set("health", "scene", "season", "s1")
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

PrismUI.Replace("ui_airBubbles.scene")
PrismUI.Open("airBubbles")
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
PrismUI.Set("harperVR", "scene", "season", "s1")
Agent("harperVR", "ui_harperVR_squareGroup01")
Agent("harperVR", "ui_harperVR_squareGroup02")
Agent("harperVR", "ui_harperVR_squareGroup03")
Agent("harperVR", "ui_harperVR_squareGroup04")
Agent("harperVR", "ui_harperVR_squareGroup05")
Agent("harperVR", "ui_harperVR_squareGroup06")
Agent("harperVR", "ui_harperVR_fill")
Agent("harperVR", "ui_harperVR_consoleText")
Agent("harperVR", "ui_harperVR_versionText")
