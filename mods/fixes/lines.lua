-- A choice waits for the lines that are being spoken. The game waits for the one with the subtitle alone. A line that
-- begins over it takes the subtitle, and the choice then cuts both off (Q-dialog-choice-cuts-overlapping-lines,
-- Q-ep106-tipped-arrows-line-cut). That second line stays silent here and gets no subtitle, as the player's answer comes
-- in its place. When two lines run already as the player answers, the choice waits for both.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local answer = Mod.Require("answer.lua")

-- Season Two can hold a choice until the scene is over, whose lines then go on.
local logic, held = "logic_dialog", "Dialog - Delay Choice"

local onCreate, onDestroy = Subtitle_OnCreate, Subtitle_OnDestroy

-- True for a line in whose place the answer comes. Only choose.lua says that an answer waits. The questions that a
-- script asks the game are no sign of it, as other mods ask them in every frame.
local quiet = guard(function(id)
  local waits = answer.waits
  if not waits or waits.silent or not answer.speaks(waits) then return end
  if SubtitleGetDlgInstanceID(id) ~= waits.dialog then return end
  if AgentExists(logic) and AgentGetProperty(logic, held) then return end
  Mod.QuietLine(id)
  return true
end)

local begins = guard(function(id) answer.lines[id] = SubtitleGetDlgInstanceID(id) end)

_G.Subtitle_OnCreate = function(id, ...)
  if quiet(id) then
    return
  end
  begins(id)
  return onCreate(id, ...)
end

_G.Subtitle_OnDestroy = function(id, ...)
  answer.lines[id] = nil
  return onDestroy(id, ...)
end
