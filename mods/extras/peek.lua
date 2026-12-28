-- The option Quick Peeks. The looks round a corner take half their time, forward and back. The game plays the scene of
-- a look at a speed of its own for each direction, 1 in most places.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local quick = 2
local agent, key = "logic_peek", "Peek - Speed %s %s"

local peeks = guard(function() return Game_ModeIsOnStack(eModePeek) end)

local quicken = guard(function()
  if not (Mod.Option("quick_peeks") and Game_ModeIsOnStack(eModePeek)) then return end
  for _, way in ipairs{ "Forward", "Reverse" } do
    for _, direction in ipairs{ "Up", "Down", "Left", "Right" } do
      local name = key:format(way, direction)
      -- The game takes these values away again as it leaves the place.
      AgentSetProperty(agent, name, AgentGetProperty(agent, name) * quick)
    end
  end
end)

-- The game can refuse to begin, and a second call changes nothing. The speeds change once for each look.
local enter = Peek_Enter
_G.Peek_Enter = function(...)
  local before = peeks()
  enter(...)
  if not before then quicken() end
end
