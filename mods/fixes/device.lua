-- The prompt of a quick time event changes with the input device. The game picks a key or a button of the controller
-- as the prompt shows and keeps it, also after the player went over to the other device
-- (Q-input-struggle-prompt-fixed-at-start).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- The prompt that each quick time event shows, and whether it is one with a ring that runs out.
local shown = {}
local cursor -- True while the prompts are those of the keyboard and the mouse

local names = { a = "Down", b = "Right", x = "Left", y = "Up" }

local function wrap(name, before)
  local call, added = _G[name], guard(before)
  if call then
    _G[name] = function(qte, ...)
      added(qte, ...)
      return call(qte, ...)
    end
  end
end

local function note(timed)
  return function(qte, action)
    if names[action] then
      shown[qte], cursor = { action = action, timed = timed }, Input_UseCursor()
    end
  end
end

local function drop(qte)
  shown[qte] = nil
end

wrap("QTE_UI_ShowPrompt", note(false))
wrap("QTE_UI_ShowTimedButton", note(true))
wrap("QTE_UI_ShowSuccess", drop)
wrap("QTE_UI_ShowFailure", drop)
wrap("QTE_UI_DoTimedButtonSuccess", drop)
wrap("QTE_UI_Reset", drop)

Callback_OnSetInputMode:Add(guard(function(useCursor)
  if useCursor == cursor then
    return
  end
  for qte, prompt in pairs(shown) do
    if qte.mProps["QTE - Showing Next Prompt"] and not qte.bActionLocked then
      if prompt.timed then
        -- The game shows it anew in the next frame, at the same place of its ring.
        local rings, name = qte.timedButtonUIControllers, "controller" .. names[prompt.action]
        if rings and rings[name] ~= "" then
          ControllerKill(rings[name])
          rings[name] = ""
        end
      else
        local at = ControllerGetTime(qte.actionUIController)
        ControllerKill(qte.actionUIController)
        qte.actionUIController = nil
        QTE_UI_ShowPrompt(qte, prompt.action)
        ControllerSetTime(qte.actionUIController, at)
      end
    end
  end
end))
