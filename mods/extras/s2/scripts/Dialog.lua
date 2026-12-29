-- What Jesse breaks in Season 2 where the game shows no chips, for the option Block Chips. The walls that he breaks in a
-- struggle are in WonderlandRideC.lua and PrisonMaze.lua.
local PrismUI, Mod = ...
Mod.Require("obvious.lua")

local chips = Mod.Require("chips.lua")
-- Small copies of a painting would be small paintings. The buttons behind this one are of wood.
local wood = chips.kind({
  count = 10,
  size = function(index) return 0.2 + 0.18 * chips.spread(index, 7) end,
  mesh = "obj_buttonWood201.d3dmesh",
})
local twigs = chips.kind({ count = 8, size = function(index) return 0.08 + 0.07 * chips.spread(index, 7) end })

chips.scenes({
  ["env_prisonMushRoom_use_painting_2.chore"] = { { 1.12, "obj_paintingOxbloodCellPrisonMushRoomA", wood } },
  ["env_underneathFredTown_use_deadBush1_2.chore"] = { { 2.46, "obj_deadBush1", twigs } },
  ["env_underneathFredTown_use_deadBush2_2.chore"] = { { 2.41, "obj_deadBush2", twigs } },
})
