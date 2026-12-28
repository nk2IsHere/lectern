-- The free walk rests while the player is on a path of a chore, such as a climb. The game leaves the walk with the
-- direction that was held as the climb began and changes it with each key of the climb. The walk then moves Jesse too,
-- and a place without walk boxes puts them at the middle of the scene (Q-ep107-tower-climb-direction-alias).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local setPad, setStick, activate =
  DirectControl_SetDPadDirection, DirectControl_SetJoystickDirection, ChoredMovement_Activate

-- The walk's last direction and how it got it. The direction is the game's own vector, which its keys change.
local set, held = setStick, Vector()
-- True while the keys' function runs, which calls the one of the stick.
local inside = false

local function pad(direction)
  inside = true
  setPad(direction)
  inside = false
end

_G.DirectControl_SetDPadDirection = function(direction)
  set, held = pad, direction
  pad(direction)
end

_G.DirectControl_SetJoystickDirection = function(direction)
  if not inside then
    set, held = setStick, direction
  end
  setStick(direction)
end

local changed = guard(function(before)
  local now = ChoredMovement_IsActive()
  if now and not before then
    pad(Vector())
  elseif before and not now then
    set(held)
  end
end)

local isActive = guard(ChoredMovement_IsActive)

_G.ChoredMovement_Activate = function(on)
  local before = isActive()
  activate(on)
  changed(before)
end
