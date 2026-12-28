-- The option Maze Explosion. The spider creepers of Ep203's maze blow a hole into its wall, and the game shows four small
-- bursts. Stones fall from the hole here, and dust stays in front of it until Jesse has climbed through. Stronger values
-- of the creepers' own effect groups change nothing on the screen.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")
local chips = Mod.Require("chips.lua")

local scene, second = "env_prisonMaze_amb_spiderCreeperAhead_1.chore", 7.12
-- The part of the wall that goes, and the stones from its hole. They lie on the ground until the scene looks away.
local wall = "obj_mazeWallPieceCapA"
local stones = {
  count = 40, size = 0.3, life = 4.4, speed = 5, floor = 0.1, mesh = "obj_blockCobblestoneA201.d3dmesh",
  low = { -6, -5.5, -4 }, high = { -4, 2, 4 },
}
-- The place of the dust, and the seconds for which new dust comes.
local hole, lasting = { -20.5, 4.5, -187 }, 8
local enabled = "Emitter - Enabled"

-- The first cloud, and the thin dust that stays.
local dust = {
  fx_extraMazeBlast = {
    ["Emitter - Max Particles"] = 50,
    ["Emitter - Spawn Burst Duration"] = 0.1,
    ["Emitter - PP Lifespan Min"] = 0.8,
    ["Emitter - PP Lifespan Max"] = 2.5,
    ["Emitter - PP Speed Min"] = 1,
    ["Emitter - PP Speed Max"] = 4,
    ["Emitter - Spawn Extent Min"] = { -1, -4, -4 },
    ["Emitter - Spawn Extent Max"] = { 1, 4, 4 },
  },
  fx_extraMazeDust = {
    ["Emitter - Max Particles"] = 40,
    ["Emitter - PP Lifespan Min"] = 2,
    ["Emitter - PP Lifespan Max"] = 4,
    ["Emitter - PP Alpha Min"] = 0.25,
    ["Emitter - PP Alpha Max"] = 0.45,
    ["Emitter - PP Speed Max"] = 0.6,
    ["Emitter - Spawn Extent Min"] = { -2, -4, -5 },
    ["Emitter - Spawn Extent Max"] = { 2, 4, 5 },
  },
}

-- Makes the emitter `name` of dust, which is off.
local function make(name, values, where)
  if not AgentExists(name) then
    AgentCreate(name, "fx_dustPuff.prop", Vector(unpack(hole)), Vector(0, 0, 0), where)
  end
  local own = AgentGetTransientProperties(name)
  for key, value in pairs(values) do
    PropertySet(own, key, type(value) == "table" and Vector(unpack(value)) or value)
  end
  PropertySet(own, enabled, false)
end

local function burst(id, chore, where)
  WaitForNextFrame()
  local controller = scenes.controller(id, chore)
  while controller and ControllerGetTime(controller) < second do
    WaitForNextFrame()
    controller = scenes.controller(id, chore)
  end
  if not controller then return end
  for name, values in pairs(dust) do make(name, values, where) end
  WaitForNextFrame()
  -- An emitter starts as it is turned on after a frame without.
  for name in pairs(dust) do PropertySet(AgentGetTransientProperties(name), enabled, true) end
  ThreadStart(chips.burst, wall, stones)
  Sleep(lasting)
  if AgentExists("fx_extraMazeDust") then
    PropertySet(AgentGetTransientProperties("fx_extraMazeDust"), enabled, false)
  end
end

Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node, id)
  local chore = DlgExchangeGetChore(dialog, node)
  if chore and ResourceGetName(chore) == scene and Mod.Option("maze_explosion") then
    ThreadStart(burst, id, chore, AgentGetScene("Jesse"))
  end
end))
