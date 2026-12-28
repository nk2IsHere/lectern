-- A choice waits for the line that is being spoken. The game does so too, but a line that begins over it takes the
-- subtitle, and the choice then cuts both off (Q-dialog-choice-cuts-overlapping-lines, Q-ep106-tipped-arrows-line-cut).
-- That second line stays silent here and gets no subtitle, as the player's answer comes in its place.
local PrismUI, Mod = ...
local answer = Mod.Require("answer.lua")

-- The game asks for the subtitle on every frame while a choice waits. After a pause the question is for another choice.
local pause = 0.25

local line, asked = nil, 0 -- the line with the subtitle as the game asked, and the time of that
local waits = false -- whether a choice waits for that line

local current, onCreate = Subtitle_GetCurrentID, Subtitle_OnCreate

_G.Subtitle_OnCreate = function(id, ...)
  if waits and not answer.silent and GetTotalTime() - asked < pause and current() == line then
    local dialog = SubtitleGetDlgInstanceID(line)
    if dialog and SubtitleGetDlgInstanceID(id) == dialog then
      Mod.QuietLine(id)
      return
    end
  end
  return onCreate(id, ...)
end

_G.Subtitle_GetCurrentID = function()
  local now, id = GetTotalTime(), current()
  -- The first question is for the line itself. Only a choice that waits asks for it again.
  waits = id == line and now - asked < pause
  line, asked = id, now
  return id
end
