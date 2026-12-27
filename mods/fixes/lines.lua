-- A choice waits for the lines that are being spoken. The game waits for the line of the subtitle alone. A line that
-- begins over it takes the subtitle, and the choice then cuts both off (Q-dialog-choice-cuts-overlapping-lines,
-- Q-ep106-tipped-arrows-line-cut).
local PrismUI, Mod = ...

-- The most lines that a choice waits for, the one with the subtitle and the next. Some idle talk goes on for a minute,
-- each line over the end of the one before, and the player wants the answer to the choice.
local most = 2
-- The game asks for the subtitle on every frame while a choice waits. After a pause the question is for another choice.
local pause = 0.25

local alive = {} -- the lines that are being spoken, with the number of their dialog
local waits, first, count -- the lines that a choice waits for, the one with its subtitle and how many they were
local asked = 0

local current, onCreate, onDestroy = Subtitle_GetCurrentID, Subtitle_OnCreate, Subtitle_OnDestroy

_G.Subtitle_OnCreate = function(id, ...)
  alive[id] = SubtitleGetDlgInstanceID(id)
  if waits and count < most and alive[id] == waits[first] then
    waits[id] = alive[id]
    count = count + 1
  end
  return onCreate(id, ...)
end

_G.Subtitle_OnDestroy = function(id, ...)
  alive[id] = nil
  return onDestroy(id, ...)
end

-- The game holds a choice while this gives the line that it had as the choice was taken.
_G.Subtitle_GetCurrentID = function()
  local now, id = GetTotalTime(), current()
  if waits and now - asked < pause then
    asked = now
    for line in pairs(waits) do
      if alive[line] then
        return first
      end
    end
    waits = nil
    return id
  end
  asked, waits = now, nil
  if alive[id] then
    waits, first, count = { [id] = alive[id] }, id, 1
  end
  return id
end
