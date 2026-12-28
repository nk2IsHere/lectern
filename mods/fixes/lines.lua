-- A choice waits for the line that is being spoken. The game does so too, but a line that begins over it takes the
-- subtitle, and the choice then cuts both off (Q-dialog-choice-cuts-overlapping-lines, Q-ep106-tipped-arrows-line-cut).
-- That second line stays silent here and gets no subtitle, as the player's answer comes in its place.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local answer = Mod.Require("answer.lua")

local onCreate = Subtitle_OnCreate

-- True for a line in whose place the answer comes. Only choose.lua says that an answer waits. The questions that a
-- script asks the game are no sign of it, as other mods ask them in every frame.
local quiet = guard(function(id)
  local waits = answer.waits
  if not waits or waits.silent or Subtitle_GetCurrentID() ~= waits.line then return end
  local dialog = SubtitleGetDlgInstanceID(waits.line)
  if dialog and SubtitleGetDlgInstanceID(id) == dialog then
    Mod.QuietLine(id)
    return true
  end
end)

_G.Subtitle_OnCreate = function(id, ...)
  if quiet(id) then
    return
  end
  return onCreate(id, ...)
end
