-- The blocks that Jesse breaks in Season 1 where the game shows no chips, for the option Block Chips. Only the parlor of
-- the mansion in Ep106 has some, and the emitter from a scene before them.
local PrismUI, Mod = ...

local emitter = "fx_blockBreakEmitter"

Mod.Require("chips.lua").scenes({
  ["env_creepyMansionGraveyard_parlor_cs_cassieEscapes_19.chore"] = {
    { 1.67, "obj_blockSandGraveyardF", "sand", emitter },
    { 3.63, "obj_blockSandGraveyardX", "sand", emitter },
    { 5.46, "obj_blockSandGraveyardR", "sand", emitter },
  },
  ["env_creepyMansionGraveyard_parlor_cs_failDig_1.chore"] = { { 3.9, "obj_blockSandGraveyardF", "sand", emitter } },
})
