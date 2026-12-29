-- What Jesse breaks in Season 1 where the game shows no chips, for the option Block Chips. The sand is in the parlor of
-- the mansion in Ep106 and the potatoes are in the swamp of Ep104.
local PrismUI, Mod = ...
Mod.Require("obvious.lua")

local chips = Mod.Require("chips.lua")
local plant = chips.kind({ count = 6, size = function(index) return 0.09 + 0.06 * chips.spread(index, 7) end })
local function potato(number, at)
  return { { at, "obj_plantPotato0" .. number, plant } }
end

chips.scenes({
  ["env_farlandsSwamp_cs_eatPotato_1.chore"] = potato(1, 0.48),
  ["env_farlandsSwamp_cs_eatPotato_2.chore"] = potato(2, 0.48),
  ["env_farlandsSwamp_cs_eatPotato_3.chore"] = potato(3, 0.84),
  ["env_farlandsSwamp_cs_takePotato_1.chore"] = potato(1, 0.48),
  ["env_farlandsSwamp_cs_takePotato_2.chore"] = potato(2, 0.48),
  ["env_farlandsSwamp_cs_takePotato_3.chore"] = potato(3, 0.84),
  ["env_farlandsSwamp_cs_takePotato_4.chore"] = potato(4, 1.08),
  ["env_creepyMansionGraveyard_parlor_cs_cassieEscapes_19.chore"] = {
    { 1.67, "obj_blockSandGraveyardF" },
    { 3.63, "obj_blockSandGraveyardX" },
    { 5.46, "obj_blockSandGraveyardR" },
    { 5.87, "obj_blockSandGraveyardParlorJ" },
  },
  ["env_creepyMansionGraveyard_parlor_cs_failDig_1.chore"] = { { 3.9, "obj_blockSandGraveyardF" } },
})
