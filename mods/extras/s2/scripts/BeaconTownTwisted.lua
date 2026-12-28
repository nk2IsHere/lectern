-- The option A Look at You. Jesse says goodbye into the camera in one ending of Ep205. In the other one Jesse looks past
-- it. Jesse looks into it here after the last line, as there with the agent that eyes and head follow. The scene stops for
-- that, as it cuts half a second later.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local target, camera = "obj_lookAtJesse", "cam_cutsceneChore"
-- The second of the scene in which the line is over, the seconds for the turn of the eyes and those of the stop.
local from, turn, hold = 8.9, 0.3, 1.2

scenes.starts({ ["env_beaconTownTwisted_return_cs_finalChoice_28.chore"] = true }, "camera_look", function(id, chore)
  scenes.atEnd(id, chore, function() Sleep(hold) end)
  if not (scenes.reach(id, chore, from) and AgentExists(target) and AgentExists(camera)) then return end
  local start, time = AgentGetWorldPos(target), 0
  -- The mood of Jesse moves the agent in each frame, and this comes after it. The camera drifts, and the look stays on it.
  local look = guard(function()
    time = math.min(time + GetFrameTime(), turn)
    AgentSetWorldPos(target, start + (AgentGetWorldPos(camera) - start) * (time / turn))
  end)
  Callback_OnPostUpdate:Add(look)
  while scenes.controller(id, chore) do WaitForNextFrame() end
  Callback_OnPostUpdate:Remove(look)
end)
