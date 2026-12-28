-- Jesse's steps are as loud as those of the others when the scene comes back as the return through the maze
-- (Q-ep203-maze-return-run-footsteps). They are twice as loud there, and Jesse keeps the hard running steps of the
-- first visit.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local quieter = guard(function()
  if LogicGet("bEnteredPrisonMaze") then
    AgentSetProperty("Jesse", "Footsteps2 - Volume", 0.5)
  end
end)

local start = PrisonMaze
_G.PrisonMaze = function(...)
  quieter()
  return start(...)
end
