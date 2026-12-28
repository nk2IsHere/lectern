-- Stops a scene of a dialog at its end for a while. The dialog goes on with its next scene afterwards. The idles of the
-- characters play on in the meantime.
local PrismUI, Mod = ...

-- The seconds before the end at which the scene stops, at least two frames.
local least = 0.05

-- The controller of the scene `chore` while the dialog `id` plays it. A scene with several cuts plays its master.
local function controllerOf(id, chore)
  local controller = DlgIsRunning(id) and DlgGetCurPlaybackController(id)
  if not controller then return end
  local played = ControllerGetChore(controller)
  if played == chore or played == ChoreGetMasterCut(chore) then return controller end
end

-- Calls `during`, which can wait, at the end of the scene `chore` that the dialog `id` starts in this frame.
return function(id, chore, during)
  ThreadStart(function()
    WaitForNextFrame()
    local controller = controllerOf(id, chore)
    while controller and ControllerGetTime(controller) < ControllerGetLength(controller) - math.max(2 * GetFrameTime(), least) do
      WaitForNextFrame()
      controller = controllerOf(id, chore)
    end
    -- The dialog can go on or stop before the end.
    if not controller then return end
    ControllerPause(controller)
    during()
    ControllerPlay(controller)
  end)
end
