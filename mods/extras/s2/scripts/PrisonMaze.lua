local PrismUI, Mod = ...
Mod.Require("weak_spot.lua")
Mod.Require("golem.lua")
Mod.Require("maze_explosion.lua")

-- The panes of the tower's window for the option Block Chips.
local panes = {}
for number = 2, 7 do
  panes[#panes + 1] = "obj_buildingBreakablePrisonMaze0" .. number
end
local chips = Mod.Require("chips.lua")
-- A pane breaks into narrow shards. They come from its lower half and fall outwards, as the camera looks through the upper
-- half at the key of the struggle.
chips.wall(panes, chips.kind({
  count = 10,
  size = function(index) return 0.07 + 0.06 * chips.spread(index, 7) end,
  life = function(index) return 0.3 + 0.2 * chips.spread(index, 11) end,
  push = function(index)
    return Vector(0.3 + 0.8 * chips.spread(index, 13), -1.5, chips.spread(index, 17) - 0.5)
  end,
  axes = { 1, 1, 0.45 },
  low = { -0.03, -0.5, -0.5 },
  high = { 0.03, -0.05, 0.5 },
}))
