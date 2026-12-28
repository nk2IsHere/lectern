-- The option More Hearts. The lava race shows the ten hearts of the other two games. Each missed prompt costs one.
-- Without a heart Jesse has lost and starts again at the last checkpoint, as after a fall into the lava.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local hearts = Mod.Require("hearts.lua")

-- The scenes of the race and those of them that show its end.
local race, full = "^env_arenaLavaRace_action_(.*)_%d+%.chore$", 10
local over = { cs_emFinishesRace = true, cs_jesseFinishesRace = true }

local racing, shown, left = false, false, full
-- The time of the last failure. A prompt with two answers fails once for each of them.
local failed
-- A fall back in the first tunnel shows the prompt before it once more, for some frames. In seconds.
local shortest = 0.25

-- The screen of a lost game follows the scene of the failure. A failure within a fight has no scene of its own, and the
-- hit shows for a moment.
local function lose()
  WaitForNextFrame()
  if not Dialog_GetCurrentID() then Sleep(1.2) end
  Death()
end

local miss = guard(function(qte)
  local now = GetTotalTime()
  if not shown or left == 0 or failed == now or now - qte.actionActivateTime < shortest then return end
  failed = now
  left = left - 1
  hearts.show(left)
  if left == 0 then ThreadStart(lose) end
end)

local update = guard(function()
  local show = racing and Mod.Option("more_hearts")
  if show == shown then return end
  shown, left = show, full
  if show then hearts.show(left) else hearts.release() end
end)

Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node)
  local chore = DlgExchangeGetChore(dialog, node)
  local part = chore and (ResourceGetName(chore) or ""):match(race)
  if part then racing = not over[part] end
end))
Mod.EveryTick(update)

-- A fall into the lava takes all hearts, as a lost fight does in the other two games.
Callback_OnDeath:Add(guard(function()
  if shown and left > 0 then
    left = 0
    hearts.show(left)
  end
end))

local failure, timed = QTE_UI_ShowFailure, QTE_UI_DoTimedButtonSuccess
_G.QTE_UI_ShowFailure = function(qte, ...)
  miss(qte)
  return failure(qte, ...)
end
_G.QTE_UI_DoTimedButtonSuccess = function(qte, prompt, success, ...)
  if not success then miss(qte) end
  return timed(qte, prompt, success, ...)
end
