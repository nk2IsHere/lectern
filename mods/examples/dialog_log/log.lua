-- The entries of the log. The game starts its Lua anew with each part of an episode, and Mod.Set keeps them.
local PrismUI, Mod = ...
local log = {}

-- The most entries of the log, as many as the option can ask for.
local most = 400

function log.count()
  return Mod.Get("count") or 0
end

function log.entry(n)
  return Mod.Get("entry" .. n)
end

local function add(entry)
  local n = log.count() + 1
  Mod.Set("count", n)
  Mod.Set("entry" .. n, entry)
  Mod.Set("entry" .. n - most, nil)
end

-- "WhitePumpkin" is "White Pumpkin" and "Guard2" is "Guard". A few names are one word.
local whole = { CaptainSparklez = true, LDShadowLady = true, McKay = true, StacyPlays = true, StampyCat = true }
local function words(name)
  if whole[name] then
    return name
  end
  name = name:gsub("%d+$", ""):gsub("(%l)%u$", "%1"):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
  return (name:gsub("^%l", string.upper))
end

-- "adv_orderHallTreasureRoom201.scene" is "Order Hall Treasure Room".
local function titleOf(file)
  return words((file:gsub("%.scene$", ""):gsub("^%l+_", ""):gsub("MC%d*$", "")))
end

-- Starts a new part of the log when the game went to another scene.
local function scene()
  local at = Game_GetScene()
  local title = at and titleOf(ResourceGetName(at))
  if title and title ~= Mod.Get("scene") then
    Mod.Set("scene", title)
    add { kind = "scene", text = title }
  end
end

function log.line(speaker, text, color)
  if text == "" then
    return
  end
  scene()
  local function part(v)
    return math.floor(v * 255 + 0.5)
  end
  local hex = color and string.format("#%02x%02x%02x", part(color.r), part(color.g), part(color.b))
  add { kind = "line", who = words(speaker), text = text, color = hex }
end

function log.choice(c)
  scene()
  add { kind = "choice", options = c.options, option = c.option }
  Mod.Set("choice", log.count())
end

-- The game shows its note some seconds after the choice, when other lines can follow it.
function log.note(c)
  local n = Mod.Get("choice")
  local entry = n and log.entry(n)
  if entry then
    entry.note = c.note
    Mod.Set("entry" .. n, entry)
  end
end

return log
