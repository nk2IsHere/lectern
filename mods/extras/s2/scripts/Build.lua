-- The options Bigger Fred's Head and Statue on the Ground, for the free builds of Season Two.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local size, blockProp = "Free Build - Dimensions", "build_renderable.prop"
local head, statue = "freeBuild_fredHead", "obj_freebuild_statue"

local function hasBlocks(agent)
  for _, child in ipairs(AgentGetChildren(agent) or {}) do
    if PropertyHasGlobal(child.mProps, blockProp) then return true end
  end
  return false
end

-- The deck at Fred's house has room on all sides of the grid of seven by seven. The other builds fill their plots.
local function setupHead(agent)
  local own = AgentGetProperty(agent, size)
  PropertyAddKeyCallback(agent.mProps, "Free Build - Active", guard(function(_, active)
    -- The blocks lie around the middle of the grid that they were built in, which keeps its size.
    if not active or hasBlocks(agent) then return end
    local more = Mod.Option("bigger_head") and 2 or 0
    AgentSetProperty(agent, size, Vector(own.x + more, own.y, own.z + more))
  end))
  PropertyAddKeyCallback(agent.mProps, "Free Build - Load", guard(function(_, finished)
    if not finished then return end
    -- A save has the size of its build, and the game does not read it.
    local saved = SaveLoad_GetSlotValue(head)
    if saved and PropertyExists(saved, size) then AgentSetProperty(agent, size, PropertyGet(saved, size)) end
  end))
end

-- The pad under the statue is an object of its own on level ground. A save has the places of the blocks in the grid
-- alone, and the later scenes put the statue on their own pads.
local pad, height, town = "obj_pedestalHouseSurfShop", 1, "adv_beaconTown.scene"

local function setupStatue(agent)
  local down = false
  local lower = guard(function(_, value)
    local on = Mod.Option("statue_on_ground")
    if not value or on == down or not (AgentExists(town) and AgentExists(pad)) then return end
    down = on
    local pos = AgentGetPos(agent)
    pos.y = pos.y + (on and -height or height)
    AgentSetPos(agent, pos)
    AgentHide(pad, on)
  end)
  PropertyAddKeyCallback(agent.mProps, "Free Build - Active", lower)
  PropertyAddKeyCallback(agent.mProps, "Free Build - Load", lower)
end

-- The callbacks of these two run before the game's own, which are added as the scene starts.
EngineAddOnAgentSetupCallback(guard(function(agent)
  if not PropertyHasGlobal(agent.mProps, "freeBuild.prop") then return end
  local name = AgentGetName(agent)
  if name == head then
    setupHead(agent)
  elseif name == statue then
    setupStatue(agent)
  end
end))
