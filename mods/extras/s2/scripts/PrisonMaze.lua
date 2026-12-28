local PrismUI, Mod = ...
Mod.Require("weak_spot.lua")
Mod.Require("golem.lua")
Mod.Require("maze_explosion.lua")

-- The panes of the tower's window for the option Block Chips.
local panes = {}
for number = 2, 7 do
  panes[#panes + 1] = "obj_buildingBreakablePrisonMaze0" .. number
end
-- A pane breaks into narrow shards.
Mod.Require("chips.lua").wall(panes, {
  count = 10, size = 0.2, life = 0.5, axes = { 1, 1, 0.45 }, low = { -0.03, -0.5, -0.5 }, high = { 0.03, 0.5, 0.5 },
})
