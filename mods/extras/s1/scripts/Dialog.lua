-- What Jesse breaks in Season 1 where the game shows no chips, for the option Block Chips. The sand is in the parlor of
-- the mansion in Ep106 and the potatoes are in the swamp of Ep104.
local PrismUI, Mod = ...

local plant = { count = 6, size = 0.12 }
local potatoes = { { 0.48, "obj_plantPotato01", plant } }
local others = { { 0.48, "obj_plantPotato02", plant } }

Mod.Require("chips.lua").scenes({
  ["env_farlandsSwamp_cs_eatPotato_1.chore"] = potatoes,
  ["env_farlandsSwamp_cs_eatPotato_2.chore"] = others,
  ["env_farlandsSwamp_cs_takePotato_1.chore"] = potatoes,
  ["env_farlandsSwamp_cs_takePotato_2.chore"] = others,
  ["env_creepyMansionGraveyard_parlor_cs_cassieEscapes_19.chore"] = {
    { 1.67, "obj_blockSandGraveyardF" },
    { 3.63, "obj_blockSandGraveyardX" },
    { 5.46, "obj_blockSandGraveyardR" },
    { 5.87, "obj_blockSandGraveyardParlorJ" },
  },
  ["env_creepyMansionGraveyard_parlor_cs_failDig_1.chore"] = { { 3.9, "obj_blockSandGraveyardF" } },
})
