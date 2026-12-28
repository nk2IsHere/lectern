local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local kBoxes = "adv_rivalTown.wbox"
local mThread

local function OnGround()
  return WalkBoxesValidatePosition(kBoxes, AgentGetWorldPos("Jesse"))
end

-- Q-ep201-rival-town-walkbox-rescue-snap
-- The game closes the ground around Petra and Lluna while they walk through the
-- town. When Jesse stands on the same piece of ground it moves him to the
-- nearest open one, 2.5 m away in the middle of a shot. Here the ground on
-- which he stands stays open.
local CloseGround = guard(function()
  WalkBoxesEnableAll(kBoxes)
  local bStood = OnGround()
  WalkBoxesDisableAreaAroundAgent(kBoxes, "Petra", 0.1)
  WalkBoxesDisableAreaAroundAgent(kBoxes, "Lluna", 0.1)
  if bStood and not OnGround() then
    WalkBoxesEnableAll(kBoxes)
  end
end)

local function Monitor()
  local elapsedTime = 0
  while true do
    elapsedTime = elapsedTime + GetFrameTime()
    if elapsedTime >= 0.2 then
      elapsedTime = 0
      CloseGround()
    end
    WaitForNextFrame()
  end
end

_G.RivalTown_MonitorWalkboxes = function(bEnable)
  if bEnable then
    mThread = ThreadStart(Monitor)
  else
    if mThread then
      ThreadKill(mThread)
      mThread = nil
    end
    WalkBoxesEnableAll(kBoxes)
  end
end

-- Q-ep201-llama-use-end-off-walkboxes
-- The talk with Petra and Lluna leaves Jesse beside the ground. The game moves
-- him onto it with his first step. Here he is on it as the free walk starts.
-- The game does this only while Petra and Lluna walk, and then in cutscenes too.
local OnPostUpdate = guard(function()
  if Game_GetMode() ~= eModeNavigate or OnGround() then
    return
  end
  local pos = WalkBoxesPosOnWalkBoxes(AgentGetWorldPos("Jesse"), 0, kBoxes)
  if pos then
    AgentSetWorldPos("Jesse", pos)
  end
end)

Callback_OnPostUpdate:Add(OnPostUpdate)
Callback_OnGameSceneEnd:Add(function()
  Callback_OnPostUpdate:Remove(OnPostUpdate)
end)
