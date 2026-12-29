-- With the option Quick Cuts a new shot shows at once. The game looks for its focus only after the frames for which it
-- holds the shot before, or a frame after a cut within one camera, and finds the characters that have come into the
-- frame or turned to the camera until then. Here one of them can still be on the way. The focus then goes to it at once,
-- as it is there from the first frame in the game, and not over half a second as to somebody who comes in later.
local PrismUI, Mod = ...

local held = 5 / 60 -- the seconds from a cut to another camera until the game shows the shot
local jumped = 2 / 60 -- the seconds of the two frames that begin with a cut within a camera
local camera, late = nil, -1

-- The game calls this at each cut that it finds.
local reset = LensKit_ResetAutoFocus
function _G.LensKit_ResetAutoFocus(...)
  local now = CutDetector_GetCamera()
  late = GetTotalTime() + (now ~= camera and held or jumped)
  camera = now
  return reset(...)
end

local focus = LensKit_DoAutofocus
function _G.LensKit_DoAutofocus(agent, near, far, slowly, ...)
  if slowly and Mod.Option("quick_cuts") and GetTotalTime() < late then
    slowly = false
  end
  return focus(agent, near, far, slowly, ...)
end
