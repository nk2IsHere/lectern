-- The option Maze Smoke. The spider creepers of the maze burst one after the other, each with 3 puffs and 15 clouds of
-- either smoke. The games' own larger explosions have 30 of each at one and a half times the size.
local PrismUI, Mod = ...

local groups = {}
for i = 1, 10 do groups[i] = string.format("SpiderCreeper%02d", i) end

Mod.Require("effects.lua")("maze_smoke", groups, {
  ["Emitters - Effect Scale"] = function(own) return math.max(own, 1) * 1.5 end,
  ["Emitters - Max Particles"] = function() return 45 end,
})

Mod.Require("weak_spot.lua")
