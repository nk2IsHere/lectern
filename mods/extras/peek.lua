-- The option Quick Peeks. The looks round a corner take half their time, forward and back. The game plays the scene of
-- a look at a speed of its own for each direction, 1 in most places.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local quick = 2
local agent, key = "logic_peek", "Peek - Speed %s %s"

local quicken = guard(function()
  if Mod.Option("quick_peeks") and not Game_ModeIsOnStack(eModePeek) then
    for _, way in ipairs{ "Forward", "Reverse" } do
      for _, direction in ipairs{ "Up", "Down", "Left", "Right" } do
        local name = key:format(way, direction)
        -- The game takes these values away again as it leaves the place.
        AgentSetProperty(agent, name, AgentGetProperty(agent, name) * quick)
      end
    end
  end
end)

local enter = Peek_Enter
_G.Peek_Enter = function(...)
  quicken()
  return enter(...)
end
