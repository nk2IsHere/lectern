-- Runs once the game's own scripts are loaded. Adds the log to the pause menu.
local PrismUI, Mod = ...
local log = Mod.Require("log.lua")

Mod.PauseEntry("Dialog Log", "main")

PrismUI.OnInput("main", function(item, action, value)
  if action == "open" then
    log.show()
  end
end)
