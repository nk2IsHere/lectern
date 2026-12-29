-- The key that pauses the game jumps in a free fight. The menu key pauses it there.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

local fights = guard(function()
  return FreeCombat.Active() and not Game_IsPaused()
end)

-- The button of the left stick runs, and it pauses the game in Season One.
for _, name in ipairs({ "UI_OnButtonPause", "UI_OnButtonDebugButtons" }) do
  local own = _G[name]
  if own then
    _G[name] = function(...)
      if not fights() then
        own(...)
      end
    end
  end
end
