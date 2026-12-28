-- What Jesse breaks in Season 2 where the game shows no chips, for the option Block Chips. The walls that he breaks in a
-- struggle are in WonderlandRideC.lua and PrisonMaze.lua.
local PrismUI, Mod = ...

-- Small copies of a painting would be small paintings. The buttons behind this one are of wood.
local wood = { count = 10, size = 0.3, mesh = "obj_buttonWood201.d3dmesh" }
local twigs = { count = 8, size = 0.12 }

Mod.Require("chips.lua").scenes({
  ["env_prisonMushRoom_use_painting_2.chore"] = { { 1.12, "obj_paintingOxbloodCellPrisonMushRoomA", wood } },
  ["env_underneathFredTown_use_deadBush1_2.chore"] = { { 2.46, "obj_deadBush1", twigs } },
  ["env_underneathFredTown_use_deadBush2_2.chore"] = { { 2.41, "obj_deadBush2", twigs } },
})
