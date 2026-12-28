-- Corrections of the free build of Season Two.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- The Exit button of the free build answers the pointer. The game highlights the buttons of the inventory alone
-- (Q-ep205-freebuild-exit-no-highlight). While the tutorial asks for the button, it draws the eye by growing and
-- shrinking (Q-ui-s2-highlight-under-pointer).
local button, scaleKey = "ui_freeBuild_backOutButton", "Render Global Scale"
-- The size under the pointer, and the length in seconds and the size of one swell while the tutorial asks.
local over, swell, large = 1.15, 0.8, 1.12
-- The tutorial about the Exit button and the seconds for which it shows.
local tutorial, shows = "tut_freebuild3", 6

local plain -- the button's own size, or nil while it has that
local pointed, asked = false, 0

local rollOn, rollOff = Build_OnRollOn, Build_OnRollOff

local point = guard(function(event, on)
  if event.agent and AgentGetName(event.agent) == button then
    pointed = on and not Input_UseTouch()
  end
end)

_G.Build_OnRollOn = function(event, ...)
  point(event, true)
  return rollOn(event, ...)
end

_G.Build_OnRollOff = function(event, ...)
  point(event, false)
  return rollOff(event, ...)
end

if Notification_ShowTutorial then
  local show = Notification_ShowTutorial
  local note = guard(function(name, delay)
    if name == tutorial then
      asked = GetTotalTime() + (delay or 0) + shows
    end
  end)
  _G.Notification_ShowTutorial = function(name, delay, ...)
    note(name, delay)
    return show(name, delay, ...)
  end
end

Mod.EveryTick(function()
  local now = GetTotalTime()
  local calls = now < asked
  if not (pointed or calls or plain) then
    return
  end
  if not AgentExists(button) or AgentIsHidden(button) then
    -- The scene of the free build is gone or not there yet, and the button has its own size in the next one.
    plain, pointed = nil, false
    return
  end
  if pointed or calls then
    plain = plain or AgentGetProperty(button, scaleKey)
    local size = over
    if not pointed then
      size = 1 + (large - 1) * (0.5 - 0.5 * math.cos(2 * math.pi * now / swell))
    end
    AgentSetProperty(button, scaleKey, plain * size)
  else
    AgentSetProperty(button, scaleKey, plain)
    plain = nil
  end
end)

-- A build is finished only while it is open. A Continue behind the finished statue of Ep202's ride loads its blocks,
-- and the game takes that for a build that the player finishes (Q-ep202-statue-continue-script-error).
local isOpen = guard(function()
  return Game_ModeIsOnStack(eModeFreeBuild) == true
end)
local complete = Build_OnComplete
_G.Build_OnComplete = function(...)
  if isOpen() ~= false then
    return complete(...)
  end
end

-- The blocks of a hidden build are hidden. A reload of a checkpoint makes them anew, and their group takes them for
-- hidden already (Q-ep202-statue-blocks-after-reload).
local blockProp, countKey, listKey = "build_renderable.prop", "Free Build - Number of Blocks", "Group - Hidden Children"

-- Each build with whether it was hidden in the last tick and whether it has new blocks.
local builds = {}

local function hideBlocks(build)
  local list = AgentGetProperty(build, listKey)
  local listed = {}
  for _, name in pairs(ContainerToTable(list) or {}) do
    listed[name] = true
  end
  for _, block in ipairs(AgentGetChildren(build) or {}) do
    if PropertyHasGlobal(block.mProps, blockProp) and not AgentIsHidden(block) then
      AgentHide(block, true)
      -- The group shows the blocks of its list again as it shows itself.
      local name = AgentGetName(block)
      if not listed[name] then
        ContainerInsertElement(list, name)
      end
    end
  end
end

EngineAddOnAgentSetupCallback(guard(function(agent)
  if PropertyHasGlobal(agent.mProps, "freeBuild.prop") then
    local build = { hidden = false, new = true }
    builds[AgentGetName(agent)] = build
    PropertyAddKeyCallback(agent.mProps, countKey, function()
      build.new = true
    end)
  end
end))

Mod.EveryTick(function()
  for name, build in pairs(builds) do
    if AgentExists(name) then
      local hidden = AgentIsHidden(name)
      if hidden and (build.new or not build.hidden) then
        hideBlocks(name)
        build.new = false
      end
      build.hidden = hidden
    end
  end
end)
