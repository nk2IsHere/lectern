-- Jesse hears of the thief at dinner as news once. Stacy tells it in three exchanges, and in one of them Jesse answers
-- "Thief, huh? Interesting." each time (Q-ep106-thief-line-repeat). When the news is old, that exchange ends with
-- Stacy's line.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local news = { "a pretty notorious thief", "broke into her house and stole" }
local answer = "Thief, huh?"

-- True for a line that is not to be heard again.
local known = guard(function(id)
  local text = SubtitleGetText(id) or ""
  for _, line in ipairs(news) do
    if string.find(text, line, 1, true) then
      Mod.Set("thief", true)
    end
  end
  if string.find(text, answer, 1, true) then
    local exchange = Mod.Get("thief") and DlgGetCurPlaybackController(SubtitleGetDlgInstanceID(id))
    if exchange then
      ControllerSetTime(exchange, ControllerGetLength(exchange))
      return true
    end
    Mod.Set("thief", true)
  end
end)

local onCreate = Subtitle_OnCreate
_G.Subtitle_OnCreate = function(id, ...)
  if not known(id) then
    return onCreate(id, ...)
  end
end
