-- The key that pauses the game jumps in a free fight. The menu key pauses it there.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

local jumps = guard(function()
  return FreeCombat.Active() and not Game_IsPaused()
end)

local pause = UI_OnButtonPause
_G.UI_OnButtonPause = function(...)
  if not jumps() then
    pause(...)
  end
end
