local PrismUI, Mod = ...
Mod.Require("weak_spot.lua")
Mod.Require("golem.lua")

-- The panes of the tower's window for the option Block Chips.
local panes = {}
for number = 2, 7 do
  panes[#panes + 1] = "obj_buildingBreakablePrisonMaze0" .. number
end
Mod.Require("chips.lua").wall(panes, "glass")
