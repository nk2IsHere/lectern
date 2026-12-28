-- Notes for lines.lua that an answer of the player waits. The game's functions return once the dialog has the answer.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local answer = Mod.Require("answer.lua")

-- The place of "..." among the four answers.
local silence = 4

local spoken = guard(function() return Subtitle_GetCurrentID() end)

local function noted(choose, silent)
  return function(index, ...)
    -- A second press while the first answer waits returns at once and changes nothing.
    local before = answer.waits
    answer.waits = { line = spoken(), silent = silent(index) }
    local result = choose(index, ...)
    answer.waits = before
    return result
  end
end

_G.Dialog_ActivateChoice = noted(Dialog_ActivateChoice, function(index) return index == silence end)
_G.Dialog_ActivateCrowdPlayChoice = noted(Dialog_ActivateCrowdPlayChoice, function() return false end)
_G.Dialog_ActivateDefaultChoice = noted(Dialog_ActivateDefaultChoice, function() return true end)
