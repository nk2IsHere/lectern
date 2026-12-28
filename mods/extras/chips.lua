-- The option Block Chips. A block that breaks leaves chips, by the emitter of the game's own breaking block.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local chips = {}

local prop, prefix = "fx_blockBreakEmitter.prop", "fx_extraChips_"
local enabled, sprites, tint = "Emitter - Enabled", "Emitter - Sprite Animations", "Emitter - Global Tint"
-- The chips of a block that is struck fall close to it. Those of the prop fly far, as a golem smashes its blocks.
local struck = {
  ["Emitter - Max Particles"] = 32,
  ["Emitter - PP Speed Min"] = 1.5,
  ["Emitter - PP Speed Max"] = 3.5,
  ["Emitter - PP Scale Min"] = 0.05,
  ["Emitter - PP Scale Max"] = 0.09,
}
-- The game's sheet of chips has a part for stone, cobblestone, gravel, dirt, clay, grass, oaklog, brick, bedrock and
-- glass. Other materials take the pale parts of the prop in a colour of their own.
local colours = { sand = { 0.93, 0.86, 0.64 }, wood = { 0.58, 0.42, 0.24 } }

-- The middle of a block, whose place can be a corner or the ground under it. A box of four metres is the one of an agent
-- that has none of its own.
local function middle(block)
  local low, high = AgentGetProperty(block, "Extents Min"), AgentGetProperty(block, "Extents Max")
  if not (low and high) or high.x - low.x >= 4 then return AgentGetWorldPos(block) end
  return AgentLocalToWorld(block, (low + high) * 0.5)
end

-- Sets the values of `material` on an emitter. They count above those of the scene and are in no save.
local function dress(emitter, material)
  local own = AgentGetTransientProperties(emitter)
  if not material then
    PropertySet(own, "Emitter - Max Particles", 24)
    return
  end
  for key, value in pairs(struck) do PropertySet(own, key, value) end
  local colour = colours[material]
  if colour then
    PropertySet(own, tint, Color(colour[1], colour[2], colour[3], 1))
  elseif not PropertyIsLocal(own, sprites) then
    -- A change of the emitter's list would change the prop for all others. This one is new.
    PropertyCreate(own, sprites, "Set<Symbol,less<Symbol>>")
    ContainerInsertElement(PropertyGet(own, sprites), material)
  end
end

-- Puts an emitter that is off in the place of the agent `name`. A block without a material breaks into the prop's own
-- chips. `emitter` is one of the scene that nothing else uses, as Season 1 draws none that a script makes.
function chips.place(name, material, emitter)
  local block = AgentFind(name)
  emitter = emitter or prefix .. name
  if AgentExists(emitter) then
    AgentSetWorldPos(emitter, middle(block))
  else
    AgentCreate(emitter, prop, middle(block), Vector(0, 0, 0), AgentGetScene(block))
  end
  dress(emitter, material)
  PropertySet(AgentGetTransientProperties(emitter), enabled, false)
end

-- The next burst starts as an emitter that was off for a frame is turned on.
function chips.burst(name, emitter)
  PropertySet(AgentGetTransientProperties(emitter or prefix .. name), enabled, true)
end

-- Gives an emitter of the scene its own values back.
local function release(emitter)
  if not AgentExists(emitter) then return end
  local own = AgentGetTransientProperties(emitter)
  for key in pairs(struck) do PropertyRemove(own, key) end
  for _, key in ipairs({ sprites, tint, enabled }) do PropertyRemove(own, key) end
end

-- Takes the `blocks` of a wall that go one after the other as Jesse strikes in a struggle. It can run backwards, and a
-- block breaks again then. When more than two go in one frame, the scene has cut.
function chips.wall(blocks, material)
  local shown = {}
  Mod.EveryTick(guard(function()
    if not (Mod.Option("block_chips") and AgentExists(blocks[1])) then
      if next(shown) then shown = {} end
      return
    end
    local broken = {}
    for _, name in ipairs(blocks) do
      local visible = AgentExists(name) and not AgentIsHidden(name)
      if visible and not shown[name] then
        chips.place(name, material)
      elseif shown[name] and not visible then
        broken[#broken + 1] = name
      end
      shown[name] = visible
    end
    if #broken > 2 then return end
    for _, name in ipairs(broken) do chips.burst(name) end
  end))
end

-- Breaks each of the `blocks` at its time in the scene `chore` of the dialog `id`.
local function follow(id, chore, blocks)
  WaitForNextFrame()
  for _, broken in ipairs(blocks) do
    local at, name, material, emitter = broken[1], broken[2], broken[3], broken[4]
    local controller = scenes.controller(id, chore)
    while controller and ControllerGetTime(controller) < at do
      WaitForNextFrame()
      controller = scenes.controller(id, chore)
    end
    -- The dialog can go on or stop before the end.
    if not controller then break end
    if AgentExists(name) then
      chips.place(name, material, emitter)
      WaitForNextFrame()
      chips.burst(name, emitter)
    end
  end
  -- The last chips are gone after a second.
  Sleep(1.2)
  for _, broken in ipairs(blocks) do
    if broken[4] then release(broken[4]) end
  end
end

-- Takes the blocks that the scenes break, by the name of the chore. Each has its second in the chore, its agent, its
-- material and an emitter of the scene for Season 1, in the order of time.
function chips.scenes(list)
  Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node, id)
    local chore = DlgExchangeGetChore(dialog, node)
    local blocks = chore and list[ResourceGetName(chore) or ""]
    if blocks and Mod.Option("block_chips") then ThreadStart(follow, id, chore, blocks) end
  end))
end

return chips
