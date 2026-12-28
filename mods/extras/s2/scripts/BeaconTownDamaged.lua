-- The hits of the Colossus on Beacon Town in Ep202. Each has its blocks in a file of its own, from the materials of the
-- pieces that break there. Their ways keep clear of the walls that stay, the camera, the people and the horse, the feet
-- of the Colossus and each other.
local PrismUI, Mod = ...

-- The kinds are a full block, a slab and a small block of half the size. `start` is the centre of a block in its piece
-- and `rest` its place on the ground, whose height is `ground`. It breaks loose `delay` seconds after its piece vanishes,
-- with the speed `up`, and turns forward by `quarters` on its way.
local falling = Mod.Require("falling_blocks.lua")
for _, hit in ipairs{ "gate", "stampy", "bridge", "mine", "memorial" } do falling(Mod.Require("beacon_town/" .. hit .. ".lua")) end
