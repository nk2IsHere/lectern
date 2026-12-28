-- The option Wooden Button. Jesse starts the shooting gallery of Ride B with an arrow at a stone button. In Minecraft an
-- arrow presses wooden buttons alone. Episode 3 has the same button in wood, which borrow.yml gives to this one. The
-- button stays of stone in a game folder without that episode.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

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

-- The option Dropper. The hopper beside that button drops an arrow as Jesse presses it. A hopper throws nothing out in
-- Minecraft and stops under power, and a dropper that it feeds does this. A dropper stands in its place here, with the
-- hopper on top. The agent of the hopper stays where it is without its mesh, as the player clicks on it.
local hopper, mesh = "obj_hopper", "obj_hopper201.d3dmesh"
local dropper, feeder, prop = "obj_extraDropper", "obj_extraHopper", "obj_dropper201.prop"
local low, high, front = { -19.5, 0.94, -0.54 }, { -19.5, 2.44, -0.54 }, { 0, 90, 0 }

local arrow, pressed = "obj_arrowA", "env_wonderLandRideB_use_arrows_2.chore"
-- The way of the arrow, by the second of the scene, with its place, the turn of its tip to the ground and the turn onto
-- its side. The scene shows it from the second 2.12 on, still in the dropper, and has the sound of its fall at 2.2. The
-- arrow is in Jesse's hand from the second in `taken` on.
local way = {
  { 2, -19.6, 1.44, 0, 0 }, { 2.12, -19.5, 1.44, 0, 0 }, { 2.22, -19, 1.3, 20, 0 }, { 2.34, -18.6, 0.5, 60, 0 },
  { 2.4, -18.45, 0.08, 0, 90 }, { 2.5, -18.3, 0.08, 0, 90 },
}
local taken, across = 4.168, -0.55

local function build()
  local scene = AgentGetScene(hopper)
  AgentCreate(dropper, prop, Vector(unpack(low)), Vector(unpack(front)), scene)
  AgentCreate(feeder, prop, Vector(unpack(high)), Vector(unpack(front)), scene)
  AgentSetProperty(feeder, key, mesh)
  PropertySet(AgentGetTransientProperties(hopper), key, "")
end

local function clear()
  AgentDestroy(dropper)
  AgentDestroy(feeder)
  PropertyRemove(AgentGetTransientProperties(hopper), key)
end

local function throw(second)
  local now = {}
  for index = 2, #way do
    local from, to = way[index - 1], way[index]
    if second < to[1] or index == #way then
      local part = math.min((second - from[1]) / (to[1] - from[1]), 1)
      for value = 2, 5 do now[value] = from[value] + (to[value] - from[value]) * part end
      break
    end
  end
  AgentSetWorldPos(arrow, Vector(now[2], now[3], across))
  AgentSetWorldRot(arrow, Vector(now[4], 90, now[5]))
end

-- After the chores of the frame, as the scene moves the arrow too.
Callback_OnPostUpdate:Add(guard(function()
  if not AgentExists(hopper) then return end
  local on, is = Mod.Option("dropper"), AgentExists(dropper)
  if on and not is then
    build()
  elseif is and not on then
    clear()
  end
  local second = on and scenes.second(arrow, pressed)
  if second and second >= way[1][1] and second < taken then throw(second) end
end))
