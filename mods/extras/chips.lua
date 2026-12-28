-- The option Block Chips. A block that breaks leaves small copies of itself, which have its texture and the light of its
-- place and fall quickly. The game's own emitters of chips have neither. Season 1 also draws no emitter of a script.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local chips = {}

local gravity, prefix = 16, "obj_extraChip_"

-- The number `index` of an even spread over 0 to 1. The random numbers of the game stay as they are, since its scenes use
-- them. Each value of a chip has a `prime` of its own, so that no two values of the chips go together in a line.
function chips.spread(index, prime)
  return index * math.sqrt(prime) % 1
end
local spread = chips.spread

-- What a kind of chips can have, and the usual values. `count` is their number. `name` stands in the names of their
-- agents, for the second kind of the same block. `mesh` is that of another thing, for a
-- block whose small copy would look odd, and `axes` its size in each direction. `low` and `high` are the box around the
-- place of the block from which the chips come, which is that of the block without them. `floor` is the height on which
-- they come to lie. The functions give for a chip its size as a part of the block, the seconds until it starts and until
-- it is gone, and its first speed. That one has the way of the chip from the middle of the block.
local usual = {
  count = 12,
  size = function(index) return 0.035 + 0.03 * spread(index, 7) end,
  delay = function() return 0 end,
  life = function(index) return 0.42 + 0.28 * spread(index, 11) end,
  -- A chip leaves the middle of the block, also that of a flat one, and rises a little.
  push = function(index, out)
    local function limit(value) return math.max(-1.2, math.min(1.2, value * 2.2)) end
    return Vector(limit(out.x) + spread(index, 13) - 0.5, limit(out.y) + 1.2, limit(out.z) + spread(index, 17) - 0.5)
  end,
}
local meta = { __index = usual }

-- A kind of chips with the given values and the usual others.
function chips.kind(values)
  return setmetatable(values, meta)
end

-- Makes the chip `index` of the agent `block`, which starts later.
local function make(block, kind, index, low, high)
  local name = prefix .. (kind.name or AgentGetName(block)) .. "_" .. index
  if AgentExists(name) or not AgentDuplicate(name, block, false, false, true, true, false) then return end
  local part = Vector(spread(index, 2), spread(index, 3), spread(index, 5))
  local from = Vector(
    low.x + (high.x - low.x) * part.x,
    low.y + (high.y - low.y) * part.y,
    low.z + (high.z - low.z) * part.z
  )
  local at, middle = AgentLocalToWorld(block, from), AgentLocalToWorld(block, (low + high) * 0.5)
  if kind.mesh then AgentSetProperty(name, "D3D Mesh", kind.mesh) end
  if kind.axes then AgentSetProperty(name, "Render Axis Scale", Vector(unpack(kind.axes))) end
  AgentSetProperty(name, "Render Global Scale", kind.size(index))
  AgentSetProperty(name, "Game Selectable", false)
  AgentSetWorldRot(name, AgentGetWorldRot(block) + Vector(0, 360 * part.x, 360 * part.z))
  AgentSetWorldPos(name, at)
  AgentHide(name, true)
  local from = kind.delay(index)
  return { name = name, at = at, speed = kind.push(index, at - middle), from = from, till = from + kind.life(index) }
end

-- Moves a chip by a frame of `step` seconds. Gives false when it is gone.
local function move(chip, kind, time, step)
  if not AgentExists(chip.name) then return false end
  if time > chip.till then
    AgentDestroy(chip.name)
    return false
  end
  if time < chip.from then return true end
  if not chip.flies then
    chip.flies = true
    AgentHide(chip.name, false)
  end
  chip.speed.y = chip.speed.y - gravity * step
  chip.at = chip.at + chip.speed * step
  if kind.floor and chip.at.y < kind.floor then
    chip.at.y, chip.speed = kind.floor, Vector(0, 0, 0)
  end
  AgentSetWorldPos(chip.name, chip.at)
  return true
end

-- Breaks the agent `name` into chips of the `kind`.
function chips.burst(name, kind)
  local block = AgentFind(name)
  kind = kind or usual
  local low, high = AgentGetProperty(block, "Extents Min"), AgentGetProperty(block, "Extents Max")
  if kind.low then low, high = Vector(unpack(kind.low)), Vector(unpack(kind.high)) end
  local flying = {}
  for index = 1, kind.count do flying[index] = make(block, kind, index, low, high) end
  local time = 0
  while next(flying) do
    WaitForNextFrame()
    local step = GetFrameTime()
    time = time + step
    for index, chip in pairs(flying) do
      if not move(chip, kind, time, step) then flying[index] = nil end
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

-- Takes the blocks that the scenes break, by the name of the chore. Each has its second in the chore, its agent and the
-- kind of its chips, in the order of time.
function chips.scenes(list)
  scenes.starts(list, "block_chips", function(id, chore, blocks)
    for _, broken in ipairs(blocks) do
      if not scenes.reach(id, chore, broken[1]) then return end
      if AgentExists(broken[2]) then ThreadStart(chips.burst, broken[2], broken[3]) end
    end
  end)
end

return chips
