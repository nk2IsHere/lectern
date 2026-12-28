-- The option Charged Creepers. Every creeper of this place is a charged one, and bursts through the effect group that its
-- agent owns as it hides. The three groups of the scene are the bursts of the horde.
local PrismUI, Mod = ...

local groups = { "fxg_explosionCreeper", "fxg_explosionCreeper01", "fxg_explosionCreeper02" }
for i = 1, 30 do groups[#groups + 1] = string.format("Creeper%02d", i) end

Mod.Require("effects.lua")("charged_creepers", groups, {
  ["Emitters - Effect Scale"] = function(own) return math.max(own, 1) * 2.5 end,
})
