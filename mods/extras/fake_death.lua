-- The options Fake Death and Longer Defeat, both at Jesse's defeat in the walls battle. The first puts the screen of a
-- lost game between the defeat and the shot of the respawn pit. It is the game's own screen, and the click on it goes on
-- with the scene and loads nothing. The second leaves Jesse alone in the pit for a moment longer.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local atEnd = Mod.Require("scenes.lua").atEnd

local scene, input = "ui_death", "Death.imap"
-- The seconds that the screen waits for a click. They are enough to read it and to reach for the button. Nobody waits
-- longer for a real one, as it never goes on alone.
local patience = 6
-- The seconds until the screen has faded to black, and those for which it stays black as the next shot starts.
local fade, black = 0.18, 0.12
-- The seconds that Jesse stands in the pit after his last words there.
local alone = 2.5

-- True while the screen is a fake, and once it got its click.
local faking, clicked = false, false

local function has(list, item)
  for _, other in ipairs(list) do
    if other == item then return true end
  end
end

local function die()
  local funcs, before = Callback_OnSetInputMode.mFuncs, {}
  for i, func in ipairs(funcs) do before[i] = func end
  faking, clicked = true, false
  -- The game's function shows the screen, pauses the scene and takes the input.
  SceneAdd(scene, "Death_ShowUI")
  local waited = 0
  while not clicked and waited < patience do
    WaitForNextFrame()
    if InputMapperIsActive(input) then waited = waited + GetFrameTime() end
  end
  faking = false
  InputMapperDeactivate(input)
  local hide = ChorePlay(AgentGetProperty(SceneGetSceneAgent(scene), kUIChoreClose))
  Sleep(fade)
  ControllerPause(hide)
  Game_PopMode(eModeDialogBox)
  ThreadStart(function()
    Sleep(black)
    ControllerPlay(hide)
    ControllerWait(hide)
    -- The function of the screen for another input device goes with it. A real death adds both again.
    for i = #funcs, 1, -1 do
      if not has(before, funcs[i]) then Callback_OnSetInputMode:Remove(funcs[i]) end
    end
    SceneRemove(scene)
  end)
end

local press = Death_OnButtonPress
_G.Death_OnButtonPress = function(...)
  if faking then
    clicked = true
  else
    return press(...)
  end
end

local part = "env_arenaWalls_battle_cs_%s_%d.chore"
local defeat, pit = part:format("jesseEliminated", 2), part:format("respawnPit", 1)

Callback_DialogOnExchangeBegin:Add(guard(function(file, node, id)
  local chore = DlgExchangeGetChore(file, node)
  local played = chore and ResourceGetName(chore)
  if played == defeat and Mod.Option("fake_death") then
    ThreadStart(Preload_Scene, scene, nil, 0)
    atEnd(id, chore, die)
  elseif played == pit and Mod.Option("longer_defeat") then
    atEnd(id, chore, function() Sleep(alone) end)
  end
end))
