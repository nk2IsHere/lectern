-- What Jesse breaks in Season 2 where the game shows no chips, for the option Block Chips. The walls that he breaks in a
-- struggle are in WonderlandRideC.lua and PrisonMaze.lua.
local PrismUI, Mod = ...

Mod.Require("chips.lua").scenes({
  ["env_prisonMushRoom_use_painting_2.chore"] = { { 1.12, "obj_paintingOxbloodCellPrisonMushRoomA", "wood" } },
  ["env_underneathFredTown_use_deadBush1_2.chore"] = { { 2.46, "obj_deadBush1", "wood" } },
  ["env_underneathFredTown_use_deadBush2_2.chore"] = { { 2.41, "obj_deadBush2", "wood" } },
})
