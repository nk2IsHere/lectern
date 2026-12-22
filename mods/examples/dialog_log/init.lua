-- Runs once the game's own scripts are loaded. It writes down what the game shows and adds the log to the pause menu.
local PrismUI, Mod = ...
local log = Mod.Require("log.lua")
local view = Mod.Require("view.lua")

local none = -1
local line = none

-- The game gives each line of dialog a number and has none while nobody speaks.
Mod.EveryTick(function()
  local now = Subtitle_GetCurrentID()
  if now ~= line and now ~= none then
    log.line(SubtitleGetAgentName(now), SubtitleGetText(now), AgentGetProperty("ui_subtitle_text", kTextColor))
  end
  line = now
end)

Mod.On("choice", log.choice)
Mod.On("note", log.note)

Mod.PauseEntry("Dialog Log", "main")
PrismUI.OnInput("main", function(item, action)
  if action == "open" then
    view.show()
  end
end)
