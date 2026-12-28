-- The option Farmland. Jesse replants wheat in Ep108 on a plot of plain dirt. Wheat grows on farmland alone in Minecraft.
-- The swamp of Ep104 has the texture of it, which borrow.yml gives to this episode. A game folder without that episode
-- keeps the dirt. The ground of the village is one mesh, so each block of the plot gets a box in it with a top that is
-- just above the dirt.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local texture, box, prefix = "tile_dirtFarmlandA.d3dtx", "obj_blockStoneBrick.d3dmesh", "obj_extraFarmland_"
-- The plot, from the corner of its first block, and the wheat, which has the light of the place.
local west, south, wide, deep, height = 42, -14, 5, 3, 0.005
local wheat = "obj_stalksWheatA"

local function plough()
  for index = 0, wide * deep - 1 do
    local name = prefix .. index
    AgentDuplicate(name, wheat, false, false, true, true, false)
    AgentSetProperty(name, "D3D Mesh", box)
    ShaderOverrideAllTextures(name, texture)
    AgentSetWorldRot(name, Vector(0, 0, 0))
    AgentSetWorldPos(name, Vector(west + index % wide + 0.5, height - 0.5, south + math.floor(index / wide) + 0.5))
    AgentHide(name, false)
  end
end

Mod.EveryTick(guard(function()
  if not AgentExists(wheat) then return end
  local on, is = Mod.Option("farmland"), AgentExists(prefix .. 0)
  if on and not is and ResourceExists(texture) then
    plough()
  elseif is and not on then
    for index = 0, wide * deep - 1 do AgentDestroy(prefix .. index) end
  end
end))
