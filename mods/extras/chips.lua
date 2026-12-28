-- The option Block Chips. A block that breaks leaves small copies of itself, which have its texture and the light of its
-- place and fall quickly. The game's own emitters of chips have neither. Season 1 also draws no emitter of a script.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local chips = {}

local gravity, prefix = 16, "obj_extraChip_"
-- The number of chips of a block, their size as a part of it, the seconds until they are gone and the most metres that
-- one flies aside in a second.
local usual = { count = 12, size = 0.05, life = 0.7, speed = 1.2 }

-- An even spread over 0 to 1 without the random numbers of the game, which would give other numbers to its scenes.
local function spread(index, step)
  return (index * step) % 1
end

-- The box around the place of a block from which the chips come. A kind can have one of its own.
local function box(block, kind)
  if kind.low then return Vector(unpack(kind.low)), Vector(unpack(kind.high)) end
  return AgentGetProperty(block, "Extents Min"), AgentGetProperty(block, "Extents Max")
end

-- The first speed of a chip. It leaves the middle of the block, also that of a flat one, and rises a little.
local function push(out, x, z, most)
  local function limit(value) return math.max(-most, math.min(most, value * 2.2)) end
  return Vector(limit(out.x) + x - 0.5, limit(out.y) + most, limit(out.z) + z - 0.5)
end

-- Breaks the agent `name` into chips of the `kind`, which has other values than the usual ones. `mesh` in it is that of
-- another thing, for a block whose small copy would look odd, `axes` its size in each direction and `floor` the height on
-- which the chips come to lie.
function chips.burst(name, kind)
  local block = AgentFind(name)
  kind = kind or usual
  local count, life, most = kind.count or usual.count, kind.life or usual.life, kind.speed or usual.speed
  local low, high = box(block, kind)
  local middle, turn = AgentLocalToWorld(block, (low + high) * 0.5), AgentGetWorldRot(block)
  local bits = {}
  for index = 1, count do
    local bit = prefix .. name .. index
    if not AgentExists(bit) and AgentDuplicate(bit, block, false, false, true, true, false) then
      local x, y, z = spread(index, 0.7549), spread(index, 0.5698), spread(index, 0.4302)
      local from = Vector(low.x + (high.x - low.x) * x, low.y + (high.y - low.y) * y, low.z + (high.z - low.z) * z)
      local at = AgentLocalToWorld(block, from)
      if kind.mesh then AgentSetProperty(bit, "D3D Mesh", kind.mesh) end
      if kind.axes then AgentSetProperty(bit, "Render Axis Scale", Vector(unpack(kind.axes))) end
      AgentSetProperty(bit, "Render Global Scale", (kind.size or usual.size) * (0.7 + 0.6 * spread(index, 0.618)))
      AgentSetProperty(bit, "Game Selectable", false)
      AgentSetWorldRot(bit, turn + Vector(0, 360 * x, 360 * z))
      AgentSetWorldPos(bit, at)
      AgentHide(bit, false)
      bits[index] = { name = bit, at = at, speed = push(at - middle, x, z, most), life = life * (0.6 + 0.4 * y) }
    end
  end
  local time = 0
  while next(bits) do
    WaitForNextFrame()
    local step = GetFrameTime()
    time = time + step
    for index, bit in pairs(bits) do
      if not AgentExists(bit.name) then
        bits[index] = nil
      elseif time > bit.life then
        AgentDestroy(bit.name)
        bits[index] = nil
      else
        bit.speed.y = bit.speed.y - gravity * step
        bit.at = bit.at + bit.speed * step
        if kind.floor and bit.at.y < kind.floor then
          bit.at.y, bit.speed = kind.floor, Vector(0, 0, 0)
        end
        AgentSetWorldPos(bit.name, bit.at)
      end
    end
  end
end

-- Takes the `blocks` of a wall that go one after the other as Jesse strikes in a struggle. It can run backwards, and a
-- block breaks again then. When more than two go in one frame, the scene has cut.
function chips.wall(blocks, kind)
  local shown = {}
  Mod.EveryTick(guard(function()
    if not (Mod.Option("block_chips") and AgentExists(blocks[1])) then
      if next(shown) then shown = {} end
      return
    end
    local broken = {}
    for _, name in ipairs(blocks) do
      local visible = AgentExists(name) and not AgentIsHidden(name)
      if shown[name] and not visible then broken[#broken + 1] = name end
      shown[name] = visible
    end
    if #broken > 2 then return end
    for _, name in ipairs(broken) do ThreadStart(chips.burst, name, kind) end
  end))
end

-- Breaks each of the `blocks` at its time in the scene `chore` of the dialog `id`.
local function follow(id, chore, blocks)
  WaitForNextFrame()
  for _, broken in ipairs(blocks) do
    local at, name, kind = broken[1], broken[2], broken[3]
    local controller = scenes.controller(id, chore)
    while controller and ControllerGetTime(controller) < at do
      WaitForNextFrame()
      controller = scenes.controller(id, chore)
    end
    -- The dialog can go on or stop before the end.
    if not controller then return end
    if AgentExists(name) then ThreadStart(chips.burst, name, kind) end
  end
end

-- Takes the blocks that the scenes break, by the name of the chore. Each has its second in the chore, its agent and the
-- kind of its chips, in the order of time.
function chips.scenes(list)
  Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node, id)
    local chore = DlgExchangeGetChore(dialog, node)
    local blocks = chore and list[ResourceGetName(chore) or ""]
    if blocks and Mod.Option("block_chips") then ThreadStart(follow, id, chore, blocks) end
  end))
end

return chips
