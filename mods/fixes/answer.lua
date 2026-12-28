-- The lines with words that are being spoken, by their number, each with its dialog, and the answer of the player that waits for
-- some of them. `waits` is nil or has the `dialog` and its `lines` at the time of the answer. `silent` in it is true for
-- "...", after which the others talk on until the time is up.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local answer = { lines = {} }

-- True while a line still runs that the answer `waits` for. The game knows no dialog of a line that is gone.
answer.speaks = guard(function(waits)
  for id in pairs(waits.lines) do
    if answer.lines[id] and SubtitleGetDlgInstanceID(id) == waits.dialog then return true end
  end
end)

return answer
