-- The lines of dialog. The script hook adds them and the screen shows them.
local PrismUI, Mod = ...

local most = 100
local lines = {}
local log = {}

function log.add(speaker, text)
  if text and text ~= "" then
    table.insert(lines, { speaker = speaker, text = text })
    if #lines > most then
      table.remove(lines, 1)
    end
  end
end

-- Puts the lines into the screen, the latest first.
function log.show()
  local shown = math.min(#lines, Mod.Option("lines"))
  for i = 1, most do
    local line = i <= shown and lines[#lines + 1 - i] or {}
    local speaker = Mod.Option("speakers") and line.speaker or nil
    PrismUI.Set("main", "lines#" .. i, "speaker", speaker)
    PrismUI.Set("main", "lines#" .. i, "text", line.text)
    PrismUI.Set("main", "lines#" .. i, "first", i == 1 and shown > 0 or nil)
  end
  PrismUI.Set("main", "note", "text", shown == 0 and "Nobody has said anything yet." or "")
end

return log
