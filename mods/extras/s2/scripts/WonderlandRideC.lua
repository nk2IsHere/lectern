-- The iron blocks of the wall in Ride C for the option Block Chips.
local PrismUI, Mod = ...

local blocks = {}
for letter in ("ABCDEFGHIJKLMN"):gmatch(".") do
  blocks[#blocks + 1] = "obj_ironBreakable" .. letter .. "RideC"
end

Mod.Require("chips.lua").wall(blocks)
