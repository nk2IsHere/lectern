-- With the option Quick Cuts a new shot shows at once. The game looks for its focus only after the frames for which it
-- holds the shot before, or a frame after a cut within one camera, and finds the characters that have come into the
-- frame or turned to the camera until then. Here one of them can still be on the way. The focus then goes to it at once,
-- as it is there from the first frame in the game, and not over half a second as to somebody who comes in later.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local held = 5 / 60 -- the seconds from a cut to another camera until the game shows the shot
local jumped = 2 / 60 -- the seconds of the two frames that begin with a cut within a camera
local camera, late, first = nil, -1, 0

local cut = guard(function()
  local now = CutDetector_GetCamera()
  if now ~= camera then
    late, first = GetTotalTime() + held, 0
  else
    -- Who is found in the frame after a cut within a camera is as late in the game, however short that frame is.
    late, first = GetTotalTime() + jumped, GetFrameNumber() + 2
  end
  camera = now
end)

local isNew = guard(function()
  return GetTotalTime() < late and GetFrameNumber() >= first and Mod.Option("quick_cuts")
end)

-- The game calls this at each cut that it finds.
local reset = LensKit_ResetAutoFocus
function _G.LensKit_ResetAutoFocus(...)
  cut()
  return reset(...)
end

local focus = LensKit_DoAutofocus
function _G.LensKit_DoAutofocus(agent, near, far, slowly, ...)
  if slowly and isNew() then slowly = false end
  return focus(agent, near, far, slowly, ...)
end
