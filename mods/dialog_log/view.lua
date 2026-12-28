-- Puts the log into the screen.
local PrismUI, Mod = ...
local log = Mod.Require("log.lua")
local view = {}

-- The most options of a choice that the screen has room for.
local options = 6

local function set(item, values)
  for _, key in ipairs { "kind", "who", "text", "color", "gap", "note" } do
    PrismUI.Set("main", item, key, values[key])
  end
  for i = 1, options do
    local o = values.options and values.options[i]
    PrismUI.Set("main", item, "o" .. i, o and o.text)
    PrismUI.Set("main", item, "s" .. i, o and (o.number == values.option and "taken" or "other"))
  end
end

-- "HERO IN RESIDENCE" is "Hero in Residence".
local small = { a = true, ["and"] = true, ["in"] = true, of = true, the = true, to = true }
local function plain(title)
  if title ~= title:upper() then
    return title
  end
  title = title:lower():gsub("%a[%a']*", function(word)
    return not small[word] and word:gsub("^%l", string.upper) or nil
  end)
  return (title:gsub("^%l", string.upper))
end

-- The entries and the choices that the last call put into the screen.
local shown, stops = 0, 0

function view.show()
  local last = log.count()
  local most = math.min(last, Mod.Option("lines"))
  local choices = 0
  local entry = log.entry(last)
  -- The list counts from the bottom, where the latest entry is.
  for i = 1, most do
    local before = i < most and log.entry(last - i) or nil
    -- The speaker of several lines shows beside the first one.
    local again = before and entry.kind == "line" and before.kind == "line" and entry.who == before.who
    entry.gap = not before and 0 or again and 6 or entry.kind == "scene" and 44 or 24
    if again then
      entry.who = nil
    end
    if entry.kind == "choice" then
      entry.note = entry.note or ""
      choices = choices + 1
      PrismUI.Set("main", "choices#" .. choices, "at", i)
    end
    set("entries#" .. i, entry)
    entry = before
  end
  for i = most + 1, shown do
    set("entries#" .. i, {})
  end
  for i = choices + 1, stops do
    PrismUI.Set("main", "choices#" .. i, "at", nil)
  end
  shown, stops = most, choices
  PrismUI.Set("main", "head", "title", plain(Mod.Episode().title or ""))
  PrismUI.Set("main", "head", "empty", most == 0 and "Nobody has said anything yet." or nil)
end

return view
