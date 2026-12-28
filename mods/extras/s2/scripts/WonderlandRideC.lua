-- The iron blocks of the wall in Ride C for the option Block Chips.
local PrismUI, Mod = ...

local blocks = {}
for letter in ("ABCDEFGHIJKLMN"):gmatch(".") do
  blocks[#blocks + 1] = "obj_ironBreakable" .. letter .. "RideC"
end

local chips = Mod.Require("chips.lua")
-- The usual chips would be lost before the whole blocks of the wall.
chips.wall(blocks, chips.kind({ size = function(index) return 0.07 + 0.06 * chips.spread(index, 7) end }))
