-- The option More Buttons. In two escapes the player holds one direction and Jesse goes along a path of a chore. Here he
-- needs a button as well where he leaps, turns or takes a stroke. An answer in time keeps him moving. Without one he
-- waits there for a moment, as if the player let go of the direction, and then goes on.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- The prompts of each path with the times of its chore. `show` is the time of the prompt, `stop` the last time before
-- the leap, at which the game lets Jesse stand, and `wait` the seconds that he then stands without an answer.
local paths = {
  ["env_caveWonders_return_amb_choredRun_1.chore"] = {
    wait = 1.2,
    { show = 5.1, stop = 5.86, button = "a" },
    { show = 8.35, stop = 9.2, button = "x" },
    { show = 10.45, stop = 11.32, button = "a" },
  },
  ["env_seaTempleInterior_escape_choredMoveSwimForIt_1.chore"] = {
    wait = 0.5,
    { show = 3.2, stop = 3.95, button = "x" },
    { show = 5.9, stop = 6.65, button = "a" },
    { show = 8.6, stop = 9.35, button = "x" },
  },
}

local paused, showing, scene = "Chored Movement - Paused", "QTE - Showing Next Prompt", "ui_quicktimeEvent"

-- The path that Jesse is on, the number of its next prompt and the prompt that shows. The prompt is a stand-in for the
-- agent of a quick time event, as the event itself takes the walk away and with it the direction that the player holds.
local path, number, prompt

-- The game's agents of the two prompts and the height at which they leave room for a subtitle of two lines. The ones
-- of the game stand lower, as no line comes during its own.
local agents, height = { a = "ui_quicktimeEvent_promptDown", x = "ui_quicktimeEvent_promptLeft" }, -0.31

-- Each function of the game that shows a prompt gives it back its own place.
local function place(button)
  local pos = AgentGetPos(agents[button])
  pos.y = height
  AgentSetPos(agents[button], pos)
end

local function start(button)
  prompt = {
    mProps = { [showing] = true, ["QTE - UI Enable Alt Keyboard Keys"] = true, ["QTE - UI Show Failure"] = true },
    promptsCurrent = { button },
    waited = 0,
  }
  QTE_SetActivated(true)
  QTE_UI_ShowPrompt(prompt, button)
  place(button)
end

local function hide(button)
  Sleep(0.75)
  if prompt or Game_ModeIsOnStack(eModeQTE) then return end
  SceneHide(scene, true)
  AgentRestore(agents[button])
end

-- Ends the prompt. `result` is nil when the path or the game ended under it.
local function finish(result)
  local ended = prompt
  prompt = nil
  ended.mProps[showing] = false
  QTE_SetActivated(false)
  AgentSetProperty("Jesse", paused, false)
  local button = ended.promptsCurrent[1]
  if result then
    ThreadStart(QTE_UI_ShowSuccess, ended, button)
  else
    ended.mProps["QTE - UI Show Failure"] = result == false
    QTE_UI_ShowFailure(ended, button)
  end
  place(button)
  ThreadStart(hide, button)
end

Mod.EveryTick(guard(function()
  local controller = ChoredMovement_GetController()
  local prompts = controller and paths[ResourceGetName(ControllerGetChore(controller))]
  if prompts ~= path then path, number = prompts, 1 end
  if not path or Death_InProgress() then
    if prompt then finish() end
    return
  end
  local next, time = path[number], ControllerGetTime(controller)
  if prompt then
    if time < next.stop or Game_IsPaused() then return end
    if prompt.waited == 0 then AgentSetProperty("Jesse", paused, true) end
    prompt.waited = prompt.waited + GetFrameTime()
    if prompt.waited > path.wait then
      number = number + 1
      finish(false)
    end
  elseif next and time >= next.show then
    if time < next.stop and Mod.Option("more_buttons") then start(next.button) else number = number + 1 end
  end
end))

-- The keys and the buttons of the game's prompts, each with the prompts that it answers.
for name, buttons in pairs{
  QTE_KeyE = "ab", QTE_KeyQ = "xy", QTE_ButtonA = "a", QTE_ButtonB = "b", QTE_ButtonX = "x", QTE_ButtonY = "y",
} do
  local press = _G[name]
  local answer = guard(function()
    if prompt and not Game_IsPaused() and buttons:find(prompt.promptsCurrent[1]) then
      number = number + 1
      finish(true)
    end
  end)
  _G[name] = function(...)
    answer()
    return press(...)
  end
end
