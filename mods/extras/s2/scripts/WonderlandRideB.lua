-- The option Wooden Button. Jesse starts the shooting gallery of Ride B with an arrow at a stone button. In Minecraft an
-- arrow presses wooden buttons alone. Episode 3 has the same button in wood, which borrow.yml gives to this one. The
-- button stays of stone in a game folder without that episode.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local button, key, wood = "obj_button", "D3D Mesh", "obj_buttonWood201.d3dmesh"

Mod.EveryTick(guard(function()
  if not AgentExists(button) then return end
  -- These properties count above those of the scene and are in no save.
  local props = AgentGetTransientProperties(button)
  local on, is = Mod.Option("wooden_button"), PropertyIsLocal(props, key)
  if on and not is and ResourceExists(wood) then
    PropertySet(props, key, wood)
  elseif is and not on then
    PropertyRemove(props, key)
  end
end))
