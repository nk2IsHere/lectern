-- The option Maze Explosion. The spider creepers of Ep203's maze blow a hole into its wall, and the game shows four small
-- bursts. A cloud of dust and stones come out of the hole here, and small bits fall from it for a while. Stronger values
-- of the creepers' own effect groups change nothing on the screen.
local PrismUI, Mod = ...
local scenes = Mod.Require("scenes.lua")
local chips = Mod.Require("chips.lua")
local spread = chips.spread

-- The part of the wall that goes and the box of its hole, from the middle of that part. It is where the four creepers
-- burst, under the names of the credits.
local wall, cobblestone = "obj_mazeWallPieceCapA", "obj_blockCobblestoneA201.d3dmesh"
local low, high = { -7, -5, -3.5 }, { -5, -0.5, 4 }

-- The stones fly out of the hole in a wide cone, a few of them large. They lie at the foot of the wall until Jesse has
-- climbed it.
local stones = chips.kind({
  count = 48,
  mesh = cobblestone,
  low = low,
  high = high,
  floor = 0.12,
  size = function(index) return 0.1 + 0.3 * spread(index, 7) ^ 3 end,
  life = function() return 8.2 end,
  push = function(index)
    local speed = 4 + 8 * spread(index, 11)
    local side, up = 2 * spread(index, 13) - 1, 2 * spread(index, 17) - 0.8
    local length = math.sqrt(1 + side * side + up * up)
    return Vector(-speed / length, speed * up / length, speed * side / length)
  end,
})
-- Small bits that trickle down afterwards.
local bits = chips.kind({
  name = "trickle",
  count = 36,
  mesh = cobblestone,
  low = low,
  high = high,
  floor = 0.05,
  size = function(index) return 0.04 + 0.06 * spread(index, 7) end,
  delay = function(index) return 0.3 + 2.7 * index / 36 end,
  life = function() return 1.6 end,
  push = function(index) return Vector(-0.8 * spread(index, 13), 0, spread(index, 17) - 0.5) end,
})

-- The dust takes the light of the maze, which is dim and bluish there. The strong and brown colour makes up for it.
local place, enabled = { -22.3, 3.8, -187.3 }, "Emitter - Enabled"
local colour = { ["Emitter - Global Intensity"] = 3.2, ["Emitter - Global Tint"] = { 0.95, 0.45, 0.35, 1 } }
local dust = {
  -- The first cloud, as wide as the hole.
  fx_extraMazeBlast = {
    prop = "fx_dustDestruction.prop",
    ["Emitter - Max Particles"] = 60,
    ["Emitter - Spawn Burst Duration"] = 0.1,
    ["Emitter - Spawn Angle"] = { 360, 360, 0 },
    ["Emitter - Spawn Volume Size"] = { 1.5, 4, 7 },
    ["Emitter - PP Lifespan Min"] = 0.8,
    ["Emitter - PP Lifespan Max"] = 2.6,
    ["Emitter - PP Speed Min"] = 0.5,
    ["Emitter - PP Speed Max"] = 3,
    ["Emitter - PP Scale Min"] = 0.4,
    ["Emitter - PP Scale Max"] = 0.9,
    ["Emitter - Global Drag"] = 0.8,
  },
  -- The cloud that grows out of it and thins out.
  fx_extraMazeDust = {
    prop = "fx_dustPuff.prop",
    ["Emitter - Max Particles"] = 60,
    ["Emitter - Spawn Burst Duration"] = 0.5,
    ["Emitter - Spawn Angle"] = { 360, 360, 0 },
    ["Emitter - Spawn Extent Min"] = { -1, -2.5, -4 },
    ["Emitter - Spawn Extent Max"] = { 0.5, 1.5, 4 },
    ["Emitter - PP Lifespan Min"] = 2.5,
    ["Emitter - PP Lifespan Max"] = 5,
    ["Emitter - PP Speed Min"] = 0.6,
    ["Emitter - PP Speed Max"] = 2.4,
    ["Emitter - PP Scale Min"] = 0.8,
    ["Emitter - PP Scale Max"] = 1.6,
    ["Emitter - PP Alpha Min"] = 0.35,
    ["Emitter - PP Alpha Max"] = 0.6,
  },
}

local function set(own, values)
  for key, value in pairs(values) do
    if type(value) == "table" then
      value = value[4] and Color(unpack(value)) or Vector(unpack(value))
    end
    if key ~= "prop" then PropertySet(own, key, value) end
  end
end

-- Makes the emitter `name` of dust, which is off.
local function make(name, values)
  if not AgentExists(name) then
    AgentCreate(name, values.prop, Vector(unpack(place)), Vector(0, 0, 0), AgentGetScene(wall))
  end
  local own = AgentGetTransientProperties(name)
  set(own, colour)
  set(own, values)
  PropertySet(own, enabled, false)
end

scenes.starts({ ["env_prisonMaze_amb_spiderCreeperAhead_1.chore"] = 7.12 }, "maze_explosion", function(id, chore, second)
  if not scenes.reach(id, chore, second) then return end
  for name, values in pairs(dust) do make(name, values) end
  WaitForNextFrame()
  -- An emitter starts as it is turned on after a frame without.
  for name in pairs(dust) do PropertySet(AgentGetTransientProperties(name), enabled, true) end
  ThreadStart(chips.burst, wall, stones)
  ThreadStart(chips.burst, wall, bits)
end)
