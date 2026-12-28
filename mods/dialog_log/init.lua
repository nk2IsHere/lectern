-- Runs once the game's own scripts are loaded. It tells player.lua each line of dialog and each save. player.lua keeps the
-- log, since it stays while the game starts its Lua anew.
local PrismUI, Mod = ...

-- "WhitePumpkin" is "White Pumpkin" and "Guard2" is "Guard". A few names are one word.
local whole = { CaptainSparklez = true, LDShadowLady = true, McKay = true, StacyPlays = true, StampyCat = true }
local function words(name)
  if whole[name] then return name end
  name = name:gsub("%d+$", ""):gsub("(%l)%u$", "%1"):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
  return (name:gsub("^%l", string.upper))
end

-- "adv_orderHallTreasureRoom201.scene" is "Order Hall Treasure Room".
local function place()
  local at = Game_GetScene()
  return at and words((ResourceGetName(at):gsub("%.scene$", ""):gsub("^%l+_", ""):gsub("MC%d*$", ""))) or ""
end

local function hex(c)
  local function part(v) return math.floor(v * 255 + 0.5) end
  return c and string.format("#%02x%02x%02x", part(c.r), part(c.g), part(c.b)) or nil
end

-- The number of the playthrough's last save. A start from a save has that save's.
local function save()
  local ok, n = pcall(SaveLoad_GetSlotValue, "Latest Serial")
  return ok and tonumber(n) or 0
end

local none = -1
local line, saved, wait = none, nil, 0

Mod.EveryTick(function()
  -- The main menu at the end of an episode of Season One has no subtitles.
  if not Subtitle_GetCurrentID then return end
  -- The game gives each line of dialog a number and has none while nobody speaks.
  local now = Subtitle_GetCurrentID()
  if now ~= line and now ~= none and SubtitleGetText(now) ~= "" then
    Mod.Send("line", {
      place = place(), who = words(SubtitleGetAgentName(now)), text = SubtitleGetText(now),
      color = hex(AgentGetProperty("ui_subtitle_text", kTextColor)),
    })
  end
  line = now
  wait = wait - 1
  if wait <= 0 then
    wait = 30
    local n = save()
    if n ~= saved then Mod.Send("save", n) end
    saved = n
  end
end)
