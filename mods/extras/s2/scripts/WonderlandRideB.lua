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
local hopper, mesh, camera = "obj_hopper", "obj_hopper201.d3dmesh", "cam_cutsceneChore"
local dropper, feeder, prop = "obj_extraDropper", "obj_extraHopper", "obj_dropper201.prop"
local low, high, front = { -19.5, 0.94, -0.54 }, { -19.5, 2.44, -0.54 }, { 0, 90, 0 }

-- In one shot of both answers the camera stands beside the place and looks past the foot of the hopper. The blocks
-- would fill a third of that frame. The hopper is alone again there, from this second of the scene on.
local arrow, pressed = "obj_arrowA", "env_wonderLandRideB_use_arrows_2.chore"
local beside = { ["env_wonderLandRideB_use_arrows_1.chore"] = 1.53, [pressed] = 3.494 }
-- The light of the lamps on the hopper is baked, and a new block gets none of it. Its shadow is almost black,
-- and the pale front glares where a lamp reaches it. The two blocks are in a light group of their own, which no lamp of
-- the ride is in. Its light comes from the room and has the colour that the front of the hopper has.
local lamp, group = "light_extraDropper", 5
local colour, strength, wrap, facing = { 0.43, 0.37, 0.7, 1 }, 2.9, 1.3, { 27, -117, 0 }
-- The texture of the dropper is about three times as pale as that of the hopper.
local pale = 0.35

-- The way of the arrow, by the second of the scene, with its place, the turn of its tip to the ground and the turn onto
-- its side. The scene shows it from the second 2.12 on, still in the dropper, and has the sound of its fall at 2.2. The
-- arrow is in Jesse's hand from the second in `taken` on.
local way = {
  { 2, -19.6, 1.44, 0, 0 }, { 2.12, -19.5, 1.44, 0, 0 }, { 2.22, -19, 1.3, 20, 0 }, { 2.34, -18.6, 0.5, 60, 0 },
  { 2.4, -18.45, 0.08, 0, 90 }, { 2.5, -18.3, 0.08, 0, 90 },
}
local taken, across = 4.168, -0.55

-- Shows the two blocks, or the hopper alone.
local function show(blocks)
  if blocks == AgentIsHidden(dropper) then
    AgentHide(dropper, not blocks)
    AgentHide(feeder, not blocks)
  end
  local own = AgentGetTransientProperties(hopper)
  local is = PropertyIsLocal(own, key)
  if blocks and not is then
    PropertySet(own, key, "")
  elseif is and not blocks then
    PropertyRemove(own, key)
  end
end

local function build()
  local scene = AgentGetScene(hopper)
  AgentCreate(dropper, prop, Vector(unpack(low)), Vector(unpack(front)), scene)
  AgentCreate(feeder, prop, Vector(unpack(high)), Vector(unpack(front)), scene)
  AgentSetProperty(feeder, key, mesh)
  AgentCreate(lamp, "module_env_light.prop", Vector(unpack(high)), Vector(unpack(facing)), scene)
  -- Type 4 is an ambient light that is stronger from one side.
  local light = { Type = 4, Mobility = 2, Color = Color(unpack(colour)), Intensity = strength, Wrap = wrap }
  for name, value in pairs(light) do AgentSetProperty(lamp, "EnvLight - " .. name, value) end
  -- The groups of a light are a set of bits, which a script cannot write. A number in a key of its own takes its place.
  PropertyCreate(AgentGetTransientProperties(lamp), "EnvLight - Groups", "int", 2 ^ group)
  AgentSetProperty(dropper, "Render Diffuse Color", Color(pale, pale, pale, 1))
  AgentSetProperty(dropper, "Render EnvLight Group", group)
  AgentSetProperty(feeder, "Render EnvLight Group", group)
end

local function clear()
  show(false)
  for _, agent in ipairs{ dropper, feeder, lamp } do AgentDestroy(agent) end
end

-- Whether the camera stands beside the place now.
local function near()
  for scene, from in pairs(beside) do
    local second = scenes.second(camera, scene)
    if second and second >= from then return true end
  end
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
  if not on then return end
  show(not near())
  local second = scenes.second(arrow, pressed)
  if second and second >= way[1][1] and second < taken then throw(second) end
end))
