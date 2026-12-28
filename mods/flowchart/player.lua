-- The pages of the flowchart. chart.lua places the boxes and wires, story/ has the chapters of each episode.
local Player = ...
local layout = Player.Require("chart.lua")

-- The episode and the playthrough of the chart, its boxes and the box that was pressed once.
local shown, chart, armed
local lengths = {}

local function set(item, key, value)
  Player.SetItem("chart", item, key, value)
end

-- Fills the list `name` of the chart and empties the rows that a longer one before left.
local function fill(name, list)
  for i, row in ipairs(list) do
    for key, value in pairs(row) do
      set(name .. "#" .. i, key, value)
    end
  end
  for i = #list + 1, lengths[name] or 0 do
    for key in pairs(chart.keys[name] or {}) do
      set(name .. "#" .. i, key, nil)
    end
  end
  lengths[name] = #list
end

local function chapters(episode)
  local path = "story/" .. episode .. ".lua"
  return Player.Read(path) and Player.Require(path)
end

local function details(title, line, later, picture)
  set("pick", "title", title or "")
  set("pick", "line", line or "")
  set("pick", "later", later or "")
  set("pick", "picture", picture or "")
end

-- The picture of the save from which a box plays again.
local function pictureOf(box)
  return box.picture or box.chapter <= chart.reached and chart.strip[box.chapter].picture or nil
end

local function choose(n)
  local box = chart and chart.info[n]
  armed = nil
  if not box then return details() end
  for i, s in ipairs(chart.strip) do
    set("strip#" .. i, "color", i == box.chapter and "#ffff4a36" or "#30ffffff")
  end
  if not box.title then
    local line = box.passed and "Your save does not tell what you did here." or "You have not seen this."
    return details("?", line, nil, box.passed and pictureOf(box))
  end
  local line = box.taken and "You took this path." or "You did not take this path."
  local later = box.later
  if box.episodes then later = later and later .. ". " .. box.episodes or box.episodes end
  details(box.title, box.note and line .. " " .. box.note or line, later, pictureOf(box))
end

-- Plays on from the last save before a box, in a copy of the playthrough. An older playthrough can lack that save, and the
-- prepared place of the chapter then starts without its choices. In the main menu both take a second press. In play
-- Lectern itself asks before it leaves the game.
local function play(n)
  local box = chart and chart.info[n]
  local chapter = box and box.chapter <= chart.reached and chart.chapters[box.chapter]
  if not chapter then return end
  local save, point = shown.playthrough and box.save, box.point or chapter.point
  if not save and not point then return details(chapter.title, "This chapter has no place to start from.") end
  if armed ~= n then
    armed = n
    local more = not Player.Session() and "Press again to start." or nil
    if save then
      details("Play again from here?",
        "A copy of this playthrough starts at the last save before it. This one stays as it is.", more, pictureOf(box))
    else
      details("Play " .. chapter.title .. "?", "It starts a new playthrough without the choices of this one.", more)
    end
    if more then return end
  end
  armed = nil
  local start = { episode = shown.episode, point = not save and point or nil }
  if save then start.playthrough, start.copy = shown.playthrough, save end
  local ok, why = pcall(Player.Start, start)
  if ok then return end
  Player.Log("no start: " .. tostring(why))
  -- The reason follows the name of the call.
  why = tostring(why):match("Player%.Start: (.*)") or "it cannot start"
  details("It does not start", why:sub(1, 1):upper() .. why:sub(2) .. ".")
end

local function number(id)
  return "Season " .. (id:sub(3, 3) == "1" and "One" or "Two") .. ", Episode " .. tonumber(id:sub(4))
end

local function title(id)
  for _, e in ipairs(Player.Episodes() or {}) do
    if e.id == id then return e.title end
  end
  return ""
end

local LISTS = { "bands", "lines", "prompts", "nodes", "notes", "strip" }
-- The values that a row gets after the layout. A row shows as long as it has any value.
local LATER = { nodes = { "focus" }, strip = { "color", "picture" } }

-- Draws the chart of `shown`. Lectern reads the choices first and then sends the event library.
local function draw()
  if not shown or not Player.IsOpen("chart") then return end
  set("head", "title", title(shown.episode))
  set("head", "sub", number(shown.episode))
  local plan = chapters(shown.episode)
  -- Lectern reads the places of an episode at the first call. Player.Start needs them.
  Player.Points(shown.episode)
  local story = plan and Player.Story(shown.episode, shown.playthrough)
  if not story then
    set("wait", "text", plan and "Reading the choices" or "This episode has no chart yet.")
    return
  end
  set("wait", "text", nil)
  local function ran(node)
    return Player.Ran(shown.playthrough, shown.episode, node)
  end
  local keys = chart and chart.keys or {}
  chart = layout(shown.episode, story, plan, ran, function(node)
    return Player.AskedBy(shown.episode, node) or {}
  end)
  chart.chapters, chart.keys = plan, keys
  for _, name in ipairs(LISTS) do
    if chart[name][1] then
      keys[name] = keys[name] or {}
      for key in pairs(chart[name][1]) do
        keys[name][key] = true
      end
      for _, key in ipairs(LATER[name] or {}) do
        keys[name][key] = true
      end
    end
    fill(name, chart[name])
  end
  local first = chart.last or 1
  for i = 1, #chart.nodes do
    set("nodes#" .. i, "focus", i == first or nil)
  end
  set("head", "count", chart.seen .. " of " .. chart.total .. " choices")
  -- The strip has the width of the screen, and its pictures have the shape of a film's.
  local cell = math.min(math.floor(1784 / #chart.strip) - 8, 176)
  set("film", "cell", cell)
  set("film", "shot", cell - 24)
  set("film", "tall", (cell - 24) * 9 / 16)
  set("chart", "least", math.min(0.4, 1840 / chart.width))
  set("chart", "width", chart.width)
  set("chart", "height", chart.height)
  set("chart", "x", chart.nodes[first] and chart.nodes[first].x + 170 or 0)
  choose(first)
end

local function open(episode, playthrough)
  shown = { episode = episode, playthrough = playthrough }
end

-- The page of the main menu, one panel for each playthrough.
local cells = {}
local function list()
  local row = 0
  cells = {}
  for season = 2, 1, -1 do
    for i, p in ipairs(Player.Playthroughs(season) or {}) do
      local has = {}
      for _, id in ipairs(p.finished) do has[id] = "Finished" end
      local pictures = {}
      for _, s in ipairs(p.saves) do
        has[s.episode or ""] = has[s.episode or ""] or "Started"
        pictures[s.episode or ""] = s.picture
      end
      local own = {}
      for _, e in ipairs(Player.Episodes() or {}) do
        if e.season == season and has[e.id] then own[#own + 1] = e end
      end
      if #own > 0 then
        row = row + 1
        local item = "rows#" .. row
        Player.SetItem("episodes", item, "title", (season == 1 and "Season One" or "Season Two") .. ", Playthrough " .. i)
        for n = 1, 8 do
          local e = own[n]
          Player.SetItem("episodes", item, "e" .. n, e and "Episode " .. e.number or nil)
          Player.SetItem("episodes", item, "n" .. n, e and tostring(math.floor(e.number)) or nil)
          Player.SetItem("episodes", item, "t" .. n, e and e.title or nil)
          Player.SetItem("episodes", item, "s" .. n, e and has[e.id] or nil)
          Player.SetItem("episodes", item, "p" .. n, e and (pictures[e.id] or "") or nil)
          Player.SetItem("episodes", item, "h" .. n, e and true or nil)
          Player.SetItem("episodes", item, "f" .. n, row == 1 and n == 1 or nil)
          if e then cells[row .. ":" .. n] = { e.id, p.id } end
        end
      end
    end
  end
  Player.SetItem("episodes", "note", "text", row == 0 and "Play an episode first. Its choices then show here." or nil)
end

Player.MenuEntry("Flowchart", "episodes")
Player.PauseEntry("Flowchart", "chart")

Player.OnInput("episodes", function(item, action, value)
  if action == "open" then return list() end
  local row = item:match("^rows#(%d+)$")
  local cell = row and action:match("^e(%d)$")
  local pick = cell and cells[row .. ":" .. cell]
  if pick then
    open(pick[1], pick[2])
    Player.Open("chart")
    draw()
  end
end)

Player.OnInput("chart", function(item, action)
  if action == "open" then
    local s = Player.Session()
    if s then open(s.episode, s.playthrough) end
    return draw()
  end
  if action == "close" then armed = nil end
  local list, n = item:match("^(%a+)#(%d+)$")
  n = tonumber(n)
  if list == "nodes" then
    if action == "select" and n ~= armed then choose(n) end
    if action == "press" then play(n) end
  elseif list == "strip" and action == "press" and chart then
    set("chart", "x", chart.strip[n].at)
  end
end)

Player.On("library", function()
  if Player.IsOpen("episodes") then list() end
  draw()
end)
