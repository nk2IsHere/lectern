-- The option Dodge the Golem. Big Hank corners Jesse, Petra and Jack on the wall of the prison maze. The player can try to
-- get past him with the game's own prompts. Each answer brings the next one until he strikes, which always catches the
-- last one. The scene keeps its time.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local scene, name = "env_prisonMaze_cs_lookStairs_2.chore", "quickTimeEvent"
-- The seconds of the scene at which Hank comes closer and at which he strikes, the least time for which a prompt shows
-- and the time from an answer to the next prompt.
local from, strike, least, gap = 2.6, 5.06, 0.3, 0.2
local ways = { "left", "right", "down" }

local prompt, showing, won = "QTE Prompt - 1", "QTE - Showing Next Prompt", "QTE - Previously Won Prompt"
local failures = "QTE - Failure Count"

local function dodge(id, chore)
  local function time()
    local controller = scenes.controller(id, chore)
    return controller and ControllerGetTime(controller)
  end
  repeat WaitForNextFrame() until (time() or from) >= from
  local before, number, answered = GetPreferences()[failures], 0
  while time() and (number == 0 or answered) do
    AgentSetProperty(name, prompt, ways[number % #ways + 1])
    AgentSetProperty(name, won, 0)
    AgentSetProperty(name, showing, true)
    number, answered = number + 1, false
    local shown = 0
    while not answered and time() and (time() < strike or shown < least) do
      WaitForNextFrame()
      shown = shown + GetFrameTime()
      answered = AgentGetProperty(name, won) ~= 0
    end
    -- The prompt fails with this unless it has its answer.
    AgentSetProperty(name, showing, false)
    WaitForNextFrame()
    if answered then Sleep(gap) end
  end
  AgentSetProperty(name, prompt, "")
  -- The game makes later prompts easier after failures. This one is nobody's fault.
  GetPreferences()[failures] = before
end

Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node, id)
  local chore = DlgExchangeGetChore(dialog, node)
  if chore and ResourceGetName(chore) == scene and Mod.Option("golem") and AgentExists(name) then
    ThreadStart(dodge, id, chore)
  end
end))
