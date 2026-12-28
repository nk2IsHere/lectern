-- The entries of the log, one list for each playthrough. A save of the game puts a mark with its number into the list, and
-- a start from an older save takes out what came after that mark.
local Player = ...
local log = {}

-- The most entries of a playthrough and the most playthroughs that stay. Lectern keeps 1 MB for a mod.
local MOST, PLAYTHROUGHS = 400, 8

local key, list, at
-- Whether the first save of the session told where the game starts.
local placed = false

local function keep()
  if key then Player.Set(key, list) end
end

local function add(entry)
  list[#list + 1] = entry
  while #list > MOST do
    table.remove(list, 1)
  end
end

-- Moves the playthrough to the front and forgets the one that nobody played for the longest time.
local function touch(name)
  local names = { name }
  for _, n in ipairs(Player.Get("playthroughs") or {}) do
    if n ~= name then
      if #names < PLAYTHROUGHS then names[#names + 1] = n else Player.Set(n, nil) end
    end
  end
  Player.Set("playthroughs", names)
end

local function name(playthrough, episode)
  return "s" .. episode:sub(3, 3) .. " " .. playthrough
end

function log.open(playthrough, episode)
  key = playthrough and name(playthrough, episode) or nil
  list, at, placed = key and Player.Get(key) or {}, nil, false
  if key then touch(key) end
end

function log.close()
  keep()
  key, list, placed = nil, nil, false
end

-- A copy of a playthrough starts with the entries up to the save that it was made from.
function log.copied(c)
  local all, last = Player.Get(name(c.from, c.episode)) or {}, 0
  for i, e in ipairs(all) do
    if e.kind == "save" and e.number <= c.save then last = i end
  end
  local to = name(c.to, c.episode)
  Player.Set(to, { table.unpack(all, 1, last) })
  touch(to)
end

-- The entries without the marks.
function log.entries()
  local out = {}
  for _, e in ipairs(list or {}) do
    if e.kind ~= "save" then out[#out + 1] = e end
  end
  return out
end

local function place(name)
  if name == "" or name == at then return end
  at = name
  for i = #list, 1, -1 do
    if list[i].kind == "scene" then
      if list[i].text == name then return end
      break
    end
  end
  add { kind = "scene", text = name }
end

function log.line(l)
  if not list then return end
  place(l.place)
  add { kind = "line", who = l.who, text = l.text, color = l.color }
end

function log.choice(c)
  if not list then return end
  local options, option = {}, nil
  for i, o in ipairs(c.options) do
    options[i] = o.text
    if o.number == c.option then option = i end
  end
  add { kind = "choice", options = options, option = option }
end

-- The game shows its note some seconds after the choice, when other lines can follow it.
function log.note(c)
  for i = #(list or {}), 1, -1 do
    if list[i].kind == "choice" then
      list[i].note = c.note
      return
    end
  end
end

-- The first number of a session is the one of the save that the game starts from, 0 for a new game.
function log.save(number)
  if not list then return end
  if not placed then
    placed = true
    local last
    for i, e in ipairs(list) do
      if e.kind == "save" and e.number <= number then last = i end
    end
    for i = #list, (last or 0) + 1, -1 do
      table.remove(list, i)
    end
    return
  end
  add { kind = "save", number = number }
  keep()
end

return log
