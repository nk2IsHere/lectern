-- Notes the player's answer for lines.lua.
local PrismUI, Mod = ...
local answer = Mod.Require("answer.lua")

-- The place of "..." among the four answers.
local silence = 4

local choose, default = Dialog_ActivateChoice, Dialog_ActivateDefaultChoice

_G.Dialog_ActivateChoice = function(index, ...)
  answer.silent = index == silence
  return choose(index, ...)
end

_G.Dialog_ActivateDefaultChoice = function(...)
  answer.silent = true
  return default(...)
end
