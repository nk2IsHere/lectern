-- The scenes that a dialog plays, each a chore of one of its exchanges.
local PrismUI, Mod = ...

local scenes = {}

-- The seconds before the end at which the scene stops, at least two frames.
local least = 0.05

-- The controller of the scene `chore` while the dialog `id` plays it. A scene with several cuts plays its master.
function scenes.controller(id, chore)
  local controller = DlgIsRunning(id) and DlgGetCurPlaybackController(id)
  if not controller then return end
  local played = ControllerGetChore(controller)
  if played == chore or played == ChoreGetMasterCut(chore) then return controller end
end

-- Stops the scene `chore`, which the dialog `id` starts in this frame, at its end and calls `during`, which can wait.
-- The dialog goes on with its next scene afterwards. The idles of the characters play on in the meantime.
function scenes.atEnd(id, chore, during)
  ThreadStart(function()
    WaitForNextFrame()
    local controller = scenes.controller(id, chore)
    while controller and ControllerGetTime(controller) < ControllerGetLength(controller) - math.max(2 * GetFrameTime(), least) do
      WaitForNextFrame()
      controller = scenes.controller(id, chore)
    end
    -- The dialog can go on or stop before the end.
    if not controller then return end
    ControllerPause(controller)
    during()
    ControllerPlay(controller)
  end)
end

return scenes
