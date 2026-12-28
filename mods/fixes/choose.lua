-- An answer of the player waits for all lines that its dialog speaks. lines.lua says why.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local answer = Mod.Require("answer.lua")

-- True for the answer "...". It has no place of its own, as a list of two answers starts at another button for each
-- input device.
local function isSilence(index)
  for _, kind in ipairs{ "controller", "mouse", "touch" } do
    local button = "ui_dialog_" .. kind .. index
    if AgentExists(button) and not AgentIsHidden(button) and AgentGetProperty(button, "Text String") == "..." then
      return true
    end
  end
  return false
end

local function noted(choose, silent)
  local note = guard(function(index)
    local dialog = Dialog_GetCurrentID()
    local waits = { dialog = dialog, lines = {}, silent = silent(index) }
    for id, of in pairs(answer.lines) do
      if of == dialog then waits.lines[id] = true end
    end
    return waits
  end)
  return function(index, ...)
    -- A second press while the first answer waits returns at once and changes nothing.
    local before = answer.waits
    local waits = note(index)
    answer.waits = waits
    if waits and not waits.silent then answer.free(waits) end
    -- It returns once the dialog has the answer.
    local result = choose(index, ...)
    answer.waits = before
    return result
  end
end

_G.Dialog_ActivateChoice = noted(Dialog_ActivateChoice, isSilence)
_G.Dialog_ActivateCrowdPlayChoice = noted(Dialog_ActivateCrowdPlayChoice, function() return false end)
_G.Dialog_ActivateDefaultChoice = noted(Dialog_ActivateDefaultChoice, function() return true end)

-- True for an answer that interrupts the others, for which the game waits for nobody. So is one that is gone.
local interrupts = guard(function(id, choice)
  for _, other in pairs(DlgGetChoices(id) or {}) do
    if other["Choice ID"] == choice then
      return DlgGetObjUserPropsValue(DlgGetCurrentDialog(id), other["Choice Object ID"], "Choice - Interrupt") == true
    end
  end
  return true
end)

local select = DlgSelectChoice
_G.DlgSelectChoice = function(id, choice, ...)
  local waits = answer.waits
  if waits and waits.dialog == id and not waits.silent and interrupts(id, choice) == false then
    while answer.speaks(waits) do WaitForNextFrame() end
  end
  -- The lines of the answer itself are heard.
  answer.waits = nil
  return select(id, choice, ...)
end
