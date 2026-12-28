-- The scenes that a dialog plays, each a chore of one of its exchanges.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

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

-- The second of the `chore` that the agent plays, or nil when it plays another one. A struggle plays its scene so.
function scenes.second(agent, chore)
  if not AgentExists(agent) then return end
  for _, controller in ipairs(AgentGetControllers(agent) or {}) do
    local name = ResourceGetName(ControllerGetChore(controller))
    if name and name:lower() == chore:lower() then return ControllerGetTime(controller) end
  end
end

-- Waits in a thread for the `second` of the scene `chore`. Gives nil when the dialog goes on or stops before it.
function scenes.reach(id, chore, second)
  local controller = scenes.controller(id, chore)
  while controller and ControllerGetTime(controller) < second do
    WaitForNextFrame()
    controller = scenes.controller(id, chore)
  end
  return controller
end

-- Calls `play` with the dialog and the chore in a thread of its own as a scene of the `list` starts, a frame after it.
-- The list has the scenes by the name of their chore, and the entry is the third value. The `option` has to be on.
function scenes.starts(list, option, play)
  Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node, id)
    local chore = DlgExchangeGetChore(dialog, node)
    local entry = chore and list[ResourceGetName(chore) or ""]
    if entry and Mod.Option(option) then
      ThreadStart(function()
        WaitForNextFrame()
        play(id, chore, entry)
      end)
    end
  end))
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
