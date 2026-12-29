-- The option Torch Glow. The third torch in Harper's lab of Ep107 turns a faint line under the glass purple. The line
-- lights up here from the torch to the screen, one part after the other. Each part glows strongly at first, a light runs
-- along with it, and the frame gets brighter. The camera of the scene looks along the same way.
-- chores.yml hides the line of the scene from the moment at which it goes on until the end of the scene. A second one
-- stands in its place for that time, as the lines of the other two torches share the textures of the glow with it.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local own, line, light = "obj_redstoneLineLabInterior", "obj_extraRedstoneLine", "light_extraRedstoneLine"
local torch, placing = "obj_torchRedstoneFlat", "env_labMesaInterior_use_frameGreeter3_1.chore"
-- The light of the headset's stand reaches the walls and the floor. The new light has its kind and its groups.
local like = "light_env_VR_glow"
local mesh = "Mesh " .. own .. "_redstone%s%s - Visible"
local glow = " - Light Intensity Emissive"

-- The seconds of the scene from the switch of the line to the one back to the line of the scene.
local first, last = 1.54604, 6.4512
-- The parts of the line by the texture of their glow, in the order of the line. When each one starts, the seconds until
-- it shines at its most, and how much that is, with 1 for the glow of the game.
local parts = {
  { "tile_quartzRedstone_glow", 1.55, 0.18, 4 }, -- from the torch along the wall
  { "tile_quartzRedstoneBGlow", 2.9, 0.3, 3 }, -- the corners
  { "tile_quartzRedstone_glowB", 3.6, 0.5, 3 }, -- the way to the screen and its steps
  { "tile_redstoneT_GlowB", 4.05, 0.2, 5 }, -- the middle of the screen
  { "tile_redstoneT_Glow", 4.3, 0.45, 4 }, -- its sides
}
-- A part keeps this much of its glow after its start, falls to it in about so many seconds, and has the glow of the game
-- at the end of the scene.
local stay, falls, back = 1.8, 0.45, 0.9
-- The way of the light, by the second of the scene, its place in metres and its strength.
local way = {
  { 1.5, 10.6, 0.8, 6.5, 0 },
  { 1.7, 9.6, 0.7, 6.5, 3.2 },
  { 2.6, 3.4, 0.5, 6.7, 2.6 },
  { 3.45, 4.6, 0.4, 12.2, 2.6 },
  { 3.85, 4.5, 0.6, 15.8, 3 },
  { 4.25, 4.5, 2.4, 18.6, 4 },
  { 4.7, 4.9, 4.2, 18.8, 5.5 },
  { 5.4, 4.9, 4.2, 18.8, 2.4 },
  { last, 4.9, 4.2, 18.8, 0 },
}

local function shines(part, now)
  local _, start, rise, most = unpack(part)
  if now < start then return 0 end
  local since = now - start
  local level = since < rise and most * math.sin(since / rise * math.pi / 2)
    or stay + (most - stay) * math.exp((rise - since) / falls)
  local left = math.max(0, math.min(1, (last - now) / back))
  return since < rise and level or 1 + (level - 1) * left
end

local function along(now)
  local index = 1
  while index < #way - 1 and now >= way[index + 1][1] do index = index + 1 end
  local from, to = way[index], way[index + 1]
  local part = math.max(0, math.min(1, (now - from[1]) / (to[1] - from[1])))
  local at = {}
  for i = 2, 5 do at[i - 1] = from[i] + (to[i] - from[i]) * part end
  return at
end

local function start()
  local scene = AgentGetScene(own)
  -- A copy with the properties of the scene has the lights of the first line. A script cannot write these.
  AgentDuplicate(line, own, false, false, true)
  for _, color in ipairs{ "Blue", "Yellow", "Purple" } do
    AgentSetProperty(line, mesh:format(color, "On"), color == "Purple")
    AgentSetProperty(line, mesh:format(color, "Off"), false)
  end
  AgentSetProperty(line, "Mesh " .. own .. "_default - Visible", false)
  local props = AgentGetRuntimeProperties(line)
  for _, part in ipairs(parts) do PropertyCreate(props, part[1] .. glow, "float", 0) end
  AgentCreate(light, "light.prop", Vector(0, 0, 0), Vector(0, 0, 0), scene)
  for _, key in ipairs{ "Light Groups", "Light Type", "Dynamic on LightMap" } do
    AgentSetProperty(light, key, AgentGetProperty(like, key))
  end
  AgentSetProperty(light, "Light Color", Color(0.78, 0.36, 1, 1))
  AgentSetProperty(light, "Light Min Distance", 2.5)
  AgentSetProperty(light, "Light Max Distance", 7)
end

local function stop()
  -- An agent goes a frame after this.
  for _, name in ipairs{ line, light } do
    AgentHide(name, true)
    AgentDestroy(name)
  end
end

-- This comes after the chores of a frame. The second line shows in the same frame in which the other one hides.
Callback_OnPostUpdate:Add(guard(function()
  local now = scenes.second(torch, placing)
  -- The changes of chores.yml come with the next session after a turn of the option, and this goes with them.
  if not now or now < first or now >= last or AgentGetProperty(own, mesh:format("Purple", "On")) then
    if AgentExists(line) then stop() end
    return
  end
  if not AgentExists(line) then start() end
  local props = AgentGetRuntimeProperties(line)
  for _, part in ipairs(parts) do PropertySet(props, part[1] .. glow, shines(part, now)) end
  local x, y, z, strength = unpack(along(now))
  AgentSetWorldPos(light, Vector(x, y, z))
  AgentSetProperty(light, "Light Intensity", strength)
end))
