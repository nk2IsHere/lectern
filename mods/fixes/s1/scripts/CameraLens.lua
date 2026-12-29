-- With the option Quick Cuts a shot of another camera shows at once. The game looks for its focus only after the frames
-- for which it holds the shot before, and finds the characters that have come into the frame until then. Here one of
-- them can still be on the way. The focus then goes to it at once, as it is there from the first frame in the game, and
-- not over half a second as to somebody who comes into the frame later.
local PrismUI, Mod = ...

local hold = 5 / 60 -- the seconds from the cut until the game shows the shot
local camera, cut = nil, -1

-- The game calls this at each cut that it finds.
local reset = LensKit_ResetAutoFocus
function _G.LensKit_ResetAutoFocus(...)
  local now = CutDetector_GetCamera()
  if now ~= camera then
    camera, cut = now, GetTotalTime()
  end
  return reset(...)
end

local focus = LensKit_DoAutofocus
function _G.LensKit_DoAutofocus(agent, near, far, slowly, ...)
  if slowly and Mod.Option("quick_cuts") and GetTotalTime() - cut < hold then
    slowly = false
  end
  return focus(agent, near, far, slowly, ...)
end
