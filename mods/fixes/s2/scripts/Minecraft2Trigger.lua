-- A camera that turns with the player looks at Jesse as he walks into its area. The game turns it to him on the first
-- visit alone, and on that one only when the camera is in its table in time. On every other visit the camera shows the
-- place where he left the area and swings round (Q-ep201-pan-camera-reentry-swing, Q-ep201-pan-camera-first-entry-pitch).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local cameraOf = guard(function(agent)
  return SceneGetCamera(AgentGetScene(agent))
end)

local face = guard(function(before, camera)
  if camera and camera ~= before and camera.bPanCam then
    ReticleCameraControl_Reset()
  end
end)

local enter = Trigger_OnEnterCamera
_G.Trigger_OnEnterCamera = function(agent, trigger, ...)
  local before = cameraOf(agent)
  enter(agent, trigger, ...)
  face(before, cameraOf(agent))
end
