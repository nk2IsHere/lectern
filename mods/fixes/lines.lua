-- A choice waits for the lines that are being spoken. The game waits for the line of the subtitle alone. A line that
-- begins over it takes the subtitle, and the choice then cuts both off (Q-dialog-choice-cuts-overlapping-lines,
-- Q-ep106-tipped-arrows-line-cut).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- The most lines that a choice waits for, the one with the subtitle and the next. Some idle talk goes on for a minute,
-- each line over the end of the one before, and the player wants the answer to the choice.
local most = 2
-- The game asks for the subtitle on every frame while a choice waits. After a pause the question is for another choice.
local pause = 0.25

local alive = {} -- the lines that are being spoken, with the number of their dialog
local waits, first, count -- the lines that a choice waits for, the one with its subtitle and how many they were
local asked = 0

local current, onCreate, onDestroy = Subtitle_GetCurrentID, Subtitle_OnCreate, Subtitle_OnDestroy

local begins = guard(function(id)
  alive[id] = SubtitleGetDlgInstanceID(id)
  if waits and count < most and alive[id] == waits[first] then
    waits[id] = alive[id]
    count = count + 1
  end
end)

local ends = guard(function(id)
  alive[id] = nil
end)

_G.Subtitle_OnCreate = function(id, ...)
  begins(id)
  return onCreate(id, ...)
end

_G.Subtitle_OnDestroy = function(id, ...)
  ends(id)
  return onDestroy(id, ...)
end

-- The game holds a choice while this gives the line that it had as the choice was taken.
local awaited = guard(function(id)
  local now = GetTotalTime()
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
end)

_G.Subtitle_GetCurrentID = function()
  local id = current()
  return awaited(id) or id
end
