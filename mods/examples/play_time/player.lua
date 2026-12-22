-- Runs beside the game, from the start of Lectern to its end.
local Player = ...

-- The seconds of each episode, such as times.ep201.
local times = Player.Get("times") or {}

local function clock(seconds)
  local minutes = math.floor(seconds / 60)
  return string.format("%d h %02d min", math.floor(minutes / 60), minutes % 60)
end

-- ep201 is Season 2, Episode 1.
local function name(id)
  return "Season " .. id:sub(3, 3) .. ", Episode " .. tonumber(id:sub(4))
end

-- Gives the page its rows. The items rows#1, rows#2 and so on are the list data.rows of the screen.
local function fill()
  local ids, total, most = {}, 0, 1
  for id, seconds in pairs(times) do
    ids[#ids + 1] = id
    total = total + seconds
    most = math.max(most, seconds)
  end
  table.sort(ids)
  for i, id in ipairs(ids) do
    local row = "rows#" .. i
    Player.SetItem("times", row, "name", name(id))
    Player.SetItem("times", row, "time", clock(times[id]))
    Player.SetItem("times", row, "width", 560 * times[id] / most)
  end
  Player.SetItem("times", "total", "text", #ids == 0 and "Play an episode first." or "All episodes: " .. clock(total))
end

Player.MenuEntry("Play Time", "times")
Player.OnInput("times", function(item, action)
  if action == "open" then fill() end
end)

-- The time counts while the game runs and is kept every ten seconds.
local episode, waits = nil, 0
local function keep()
  Player.Set("times", times)
  waits = 0
end
Player.On("session", function(s) episode = s.episode end)
Player.On("sessionEnd", keep)
Player.On("frame", function(dt)
  times[episode] = (times[episode] or 0) + dt
  waits = waits + dt
  if waits > 10 then keep() end
end)

-- The player can change the key in Settings, Controls.
Player.Action("fast", "Play Faster", "h", "pad view")
Player.On("action", function(id)
  if id == "fast" then Player.Speed(Player.Option("speed")) end
end)
Player.On("actionEnd", function(id)
  if id == "fast" then Player.Speed(1) end
end)

-- Our subtitles come back with nil. The option can change in play, as the pause menu closes.
local function subtitles()
  Player.Replace("subtitle", Player.Option("subtitles") and "subtitle" or nil)
end
Player.On("session", subtitles)
Player.On("resume", subtitles)
