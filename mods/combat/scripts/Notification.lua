-- The game's tutorials of its fights name keys that a free fight does not have.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

local old = guard(function(name)
  return string.find(string.lower(name), "^tut_combat") ~= nil
end)

local show = Notification_ShowTutorial
_G.Notification_ShowTutorial = function(name, ...)
  if not old(name) then
    return show(name, ...)
  end
  if FreeCombat.Active() then
    return
  end
  -- A dialog of the game can ask for it some frames before it starts the fight.
  local more = { ... }
  ThreadStart(function()
    for _ = 1, 3 do
      WaitForNextFrame()
    end
    if not FreeCombat.Active() then
      show(name, unpack(more))
    end
  end)
end
