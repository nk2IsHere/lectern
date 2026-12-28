-- The Exit button of the free build answers the pointer. The game highlights the buttons of the inventory alone
-- (Q-ep205-freebuild-exit-no-highlight). While the tutorial asks for the button, it draws the eye by growing and
-- shrinking (Q-ui-s2-highlight-under-pointer).
local PrismUI, Mod = ...

local button, scaleKey = "ui_freeBuild_backOutButton", "Render Global Scale"
-- The size under the pointer, and the length in seconds and the size of one swell while the tutorial asks.
local over, swell, large = 1.15, 0.8, 1.12
-- The tutorial about the Exit button and the seconds for which it shows.
local tutorial, shows = "tut_freebuild3", 6

local plain -- the button's own size, or nil while it has that
local pointed, asked = false, 0

local rollOn, rollOff = Build_OnRollOn, Build_OnRollOff

local function isExit(event)
  return event.agent and AgentGetName(event.agent) == button
end

_G.Build_OnRollOn = function(event, ...)
  if isExit(event) and not Input_UseTouch() then
    pointed = true
  end
  return rollOn(event, ...)
end

_G.Build_OnRollOff = function(event, ...)
  if isExit(event) then
    pointed = false
  end
  return rollOff(event, ...)
end

if Notification_ShowTutorial then
  local show = Notification_ShowTutorial
  _G.Notification_ShowTutorial = function(name, delay, ...)
    if name == tutorial then
      asked = GetTotalTime() + (delay or 0) + shows
    end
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
