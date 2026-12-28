-- The option Falling Blocks. Large pieces of a house vanish as something hits it. Blocks of the house stand in their
-- place here, break loose one after the other and come to rest on the ground. A script of the place gives them.
-- Each block has its whole way from the start on: a flight and two bounces to a place that is known before. The same
-- hit always gives the same blocks for that reason, and no two rest in one place. A block turns forward on its way by
-- quarters. It meets the ground on an edge, tips over in the bounces and lies on a face at the end.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local prefix, prop, plank = "obj_extraFalling_", "obj_woodPlanksOak201.prop", "tile_planksWoodOakA.d3dtx"
-- Half the height and half the width of the kinds. The mesh is a cube of a metre that stands on its origin.
local kinds = { full = { 0.5, 0.5 }, slab = { 0.25, 0.5 }, small = { 0.25, 0.25 } }
-- The fall in metres for each second squared, faster than on Earth as the blocks of Minecraft are.
local gravity = 16
-- The parts of the way on the ground after the flight and the bounces, the degrees that a block then still has to turn,
-- and the parts of its speed that a bounce gives back.
local along, left, back = { 0, 0.86, 0.975, 1 }, { nil, 62, 18, 0 }, { 0.2, 0.24 }

-- The way of a block: at the start, each touch and the rest its time, height, turn and the speed upwards after it.
local function plan(block)
  local tall, wide = unpack(kinds[block.kind])
  local x, z = block.rest[1] - block.start[1], block.rest[2] - block.start[3]
  local way = { { time = block.delay, height = block.start[2], turn = 0, up = block.up } }
  for index = 2, 4 do
    local from, turn = way[index - 1], block.quarters * 90 - left[index]
    local angle = math.rad(turn)
    local height = block.ground + tall * math.abs(math.cos(angle)) + wide * math.abs(math.sin(angle))
    local speed = math.sqrt(math.max(0, from.up * from.up + 2 * gravity * (from.height - height)))
    way[index] = { time = from.time + (from.up + speed) / gravity, height = height, turn = turn,
      up = speed * (back[index - 1] or 0) }
  end
  -- The turn goes forward about an axis of the block. The block first turns to the side, by at most an eighth.
  way.x, way.z, way.tall = x, z, tall
  local heading = math.deg(math.atan2(x, z))
  way.quarter = math.floor(heading / 90 + 0.5)
  way.side = heading - 90 * way.quarter
  return way
end

local function put(block, time)
  local way, name = block.way, block.name
  local index = 1
  while index < 4 and time >= way[index + 1].time do index = index + 1 end
  local from, to = way[index], way[math.min(index + 1, 4)]
  local since = math.max(0, time - from.time)
  local part = index < 4 and since / (to.time - from.time) or 0
  local ground = along[index] + ((along[index + 1] or 1) - along[index]) * part
  local turn, side = from.turn + (to.turn - from.turn) * part, way.side * (index == 1 and part or 1)
  local height = index < 4 and from.height + from.up * since - gravity * since * since / 2 or from.height
  local x, z = block.start[1] + way.x * ground, block.start[3] + way.z * ground
  -- The centre is above the origin of the mesh, and turns with it.
  local quarter, sides, angle = way.quarter % 4, math.rad(side), math.rad(turn)
  local ahead = way.tall * math.sin(angle)
  local heading = sides + quarter * math.pi / 2
  AgentSetWorldPos(name, Vector(x - ahead * math.sin(heading), height - way.tall * math.cos(angle),
    z - ahead * math.cos(heading)))
  local tip = (quarter == 0 or quarter == 3) and turn or -turn
  AgentSetWorldRot(name, quarter % 2 == 0 and Vector(tip, side, 0) or Vector(0, side, tip))
end

-- The blocks of the hit that is prepared, falls or has fallen in this scene.
local blocks, time, last, standing = nil, nil, 0, false

local function clear()
  for _, block in ipairs(blocks or {}) do
    if AgentExists(block.name) then AgentDestroy(block.name) end
  end
  blocks, time = nil, nil
end

local function make(block, index, scene)
  local name = prefix .. index
  AgentCreate(name, prop, Vector(0, 0, 0), Vector(0, 0, 0), scene)
  AgentHide(name, true)
  if block.texture then ShaderOverrideTexture(name, plank, block.texture .. ".d3dtx") end
  if block.kind == "small" then AgentSetProperty(name, "Render Global Scale", 0.5) end
  if block.kind == "slab" then AgentSetProperty(name, "Render Axis Scale", Vector(1, 0.5, 1)) end
  block.name, block.way = name, plan(block)
  last = math.max(last, block.way[4].time)
  put(block, 0)
end

-- `house` has the scene of the hit, the scene after it, a piece that vanishes with the hit and the blocks.
return function(house)
  local fall = guard(function()
    if not blocks then return end
    if not Mod.Option("falling_blocks") then return clear() end
    if time then
      if time >= last then return end
      time = time + GetFrameTime()
    else
      local stands = not AgentIsHidden(house.piece)
      if stands or not standing then
        standing = stands
        return
      end
      time = 0
      for _, block in ipairs(blocks) do AgentHide(block.name, false) end
    end
    for _, block in ipairs(blocks) do put(block, time) end
  end)
  Callback_OnPostUpdate:Add(fall)
  -- The blocks are made while the hit is still to come, a few in each frame.
  scenes.starts({ [house.scene] = true }, "falling_blocks", function()
    clear()
    -- The name of an agent is free again in the frame after it goes.
    WaitForNextFrame()
    local scene = AgentGetScene(house.piece)
    local made = {}
    for index, block in ipairs(house.blocks) do
      make(block, index, scene)
      made[index] = block
      if index % 4 == 0 then WaitForNextFrame() end
    end
    blocks, standing = made, false
  end)
  -- The player can skip the scene of the hit. The blocks lie on the ground then.
  scenes.starts({ [house.after] = true }, "falling_blocks", function()
    if time then time = last - 0.001 end
  end)
end
