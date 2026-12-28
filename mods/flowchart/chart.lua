-- Turns the choices of an episode into the boxes, texts and wires of the chart. It places them alone and calls nothing
-- of Lectern. The lengths are pixels of the chart.
local WIDTH, HEIGHT = 340, 60 -- a box
local STEP, ROW = 520, 88 -- from column to column and from box to box
local MIDDLE, TALL = 480, 900
local LIT, GLOW, DARK = "#ff4a36", "#38ff4a36", "#5a2a26"

local LOOKS = {
  taken = { "#c23a2c", "#ffffff" },
  open = { "#8a8a8a", "#d0d0d0" },
  hidden = { "#3c3c40", "#8a8a8a" },
}

local Chart = {}
Chart.__index = Chart

local function new()
  local lists = { "bands", "lines", "prompts", "nodes", "notes", "strip" }
  local c = setmetatable({ x = 80, seen = 0, total = 0, lit = {}, glow = {}, info = {} }, Chart)
  for _, name in ipairs(lists) do
    c[name] = {}
  end
  return c
end

local function add(list, item)
  list[#list + 1] = item
end

-- A lit wire is drawn over the dark ones, with a glow around it.
function Chart:wire(x1, y1, x2, y2, lit)
  if x1 == x2 and y1 == y2 then return end
  add(lit and self.lit or self.lines, {
    x1 = x1, y1 = y1, x2 = x2, y2 = y2, w = lit and 10 or 6, color = lit and LIT or DARK,
  })
  if lit then add(self.glow, { x1 = x1, y1 = y1, x2 = x2, y2 = y2, w = 26, color = GLOW }) end
end

function Chart:box(x, y, label, look, info)
  add(self.nodes, { x = x, y = y - HEIGHT / 2, label = label, color = LOOKS[look][1], ink = LOOKS[look][2] })
  self.info[#self.nodes] = info
end

local function rows(count, middle)
  local y = {}
  for i = 1, count do
    y[i] = middle + (i - (count + 1) / 2) * ROW
  end
  return y
end

-- Joins the boxes at the heights `y` of a column to the end of the column before. `at` is the box of the path.
function Chart:join(from, x, y, at)
  if not from then return end
  local low, high = from.y, from.y
  for _, v in ipairs(y) do
    low, high = math.min(low, v), math.max(high, v)
  end
  self:wire(from.bend, low, from.bend, high)
  for _, v in ipairs(y) do
    self:wire(from.bend, v, x, v)
  end
  if from.lit and at then
    self:wire(from.x, from.y, from.bend, from.y, true)
    self:wire(from.bend, from.y, from.bend, y[at], true)
    self:wire(from.bend, y[at], x, y[at], true)
  end
end

-- Leaves the boxes at the heights `y`. The result is the start of the next join.
function Chart:leave(x, y, at)
  local out, bend = x + WIDTH, x + WIDTH + 80
  for _, v in ipairs(y) do
    self:wire(out, v, bend, v)
  end
  self:wire(bend, y[1], bend, y[#y])
  return { x = out, y = y[at or 1], bend = bend, lit = at ~= nil }
end

-- A box without its text, for a choice that the playthrough did not meet. The path goes through it when it goes on.
function Chart:unknown(from, middle, passed, chapter, save)
  self.total = self.total + 1
  self:join(from, self.x, { middle }, passed and 1 or nil)
  self:box(self.x, middle, "?", "hidden", { chapter = chapter, passed = passed, save = passed and save or nil })
  local out = self:leave(self.x, { middle }, passed and 1 or nil)
  self.x = self.x + STEP
  return out
end

local NAMES = {
  CAPTAINSPARKLEZ = "CaptainSparklez", CASSIEROSE = "Cassie Rose", DIAMONDMINECART = "TheDiamondMinecart",
  LDSHADOWLADY = "LDShadowLady", STACYPLAYS = "StacyPlays", STAMPYCAT = "StampyCat",
}

-- The name of a voice, or nothing for one of the crowd such as BEACONPERSON4.
local function name(voice)
  if NAMES[voice:upper()] then return NAMES[voice:upper()] end
  if voice == "" or voice:find("%d") then return "" end
  return voice:sub(1, 1) .. voice:sub(2):lower()
end

-- The text about the later episodes `ids` that ask for something of the episode `own`, or nil.
local function again(own, ids)
  local here, next = {}, {}
  for _, id in ipairs(ids) do
    add(id:sub(1, 3) == own:sub(1, 3) and here or next, tostring(tonumber(id:sub(4))))
  end
  local list = here[1] and here or next
  if not list[1] then return nil end
  local text = list[1]
  for i = 2, #list do
    text = text .. (i == #list and " and " or ", ") .. list[i]
  end
  text = "Comes back in Episode" .. (#list > 1 and "s " or " ") .. text
  if not here[1] then return text .. " of Season Two" end
  return next[1] and text .. " and in Season Two" or text
end

function Chart:choice(from, middle, c, chapter, later)
  self.seen, self.total = self.seen + 1, self.total + 1
  local x, y = self.x, rows(#c.options, middle)
  self:join(from, x, y, c.taken)
  add(self.prompts, {
    x = x, y = y[1] - HEIGHT / 2 - 180, who = name(c.speaker), text = c.question, color = c.color or "#aaaaaa",
  })
  for i, o in ipairs(c.options) do
    local label = o.text ~= "" and o.text or "…"
    self:box(x, y[i], label, i == c.taken and "taken" or "open", {
      chapter = chapter, title = label, taken = i == c.taken, save = c.save, picture = c.picture,
      note = i == c.taken and o.note or nil,
      later = i == c.taken and later(o.readers) or nil, episodes = i == c.taken and again(self.episode, o.episodes) or nil,
    })
    if i == c.taken then self.last = #self.nodes end
  end
  local note = y[#y] + HEIGHT / 2 + 12
  local o = c.options[c.taken]
  if o.note then
    add(self.notes, { x = x, y = note, text = o.note, color = "#ffffff" })
    note = note + 32
  end
  local back = later(o.readers)
  if back then
    add(self.notes, { x = x, y = note, text = back, color = "#ffb347" })
    note = note + 32
  end
  local far = again(self.episode, o.episodes)
  if far then add(self.notes, { x = x, y = note, text = far, color = "#ffd866" }) end
  local out = self:leave(x, y, c.taken)
  self.x = x + STEP
  return out
end

-- The text about the later episodes that ask for the way `w`, or nil.
function Chart:asks(w)
  for _, node in ipairs(w.when or {}) do
    local text = again(self.episode, self.asked(node))
    if text then return text end
  end
end

-- The ways of a split stand below each other. The one that was played has its choices and the others one hidden box, or
-- a wire alone when they have none.
function Chart:split(from, ways, at, chapter, draw, save)
  self.seen, self.total = self.seen + 1, self.total + 1
  local x, y, played = self.x, rows(#ways, MIDDLE), ways[at]
  self:join(from, x, y, at)
  for i, w in ipairs(ways) do
    self:box(x, y[i], w.title, i == at and "taken" or "open", {
      chapter = chapter, title = w.title, taken = i == at, point = w.point, save = save,
      episodes = i == at and self:asks(w) or nil,
    })
  end
  local far = self:asks(played)
  if far then add(self.notes, { x = x, y = y[#y] + HEIGHT / 2 + 12, text = far, color = "#ffd866" }) end
  self.last = #self.nodes - #ways + at
  self.x = x + STEP
  local more = false
  for _, w in ipairs(ways) do
    more = more or #w.choices > 0
  end
  if not more then return self:leave(x, y, at) end
  local out, bend = x + WIDTH, x + WIDTH + 50
  local start = { x = out, y = y[at], bend = bend, lit = true }
  local first = self.x
  local stop = start
  for _, choice in ipairs(played.choices) do
    stop = draw(stop, MIDDLE - 90, choice)
  end
  if #played.choices == 0 then
    self.x = self.x + STEP
    stop = { x = out, y = y[at], bend = self.x - STEP + WIDTH + 80, lit = true }
  end
  local n = 0
  for i = 1, #ways do
    if i ~= at then
      local lane, turn = MIDDLE + 290 + n * 100, bend + 50 + n * 20
      self:wire(out, y[i], turn, y[i])
      self:wire(turn, y[i], turn, lane)
      if #ways[i].choices > 0 then
        self:wire(turn, lane, first, lane)
        self:box(first, lane, "?", "hidden", { chapter = chapter })
        add(self.notes, { x = first, y = lane + HEIGHT / 2 + 12, text = "Not seen yet", color = "#aaaaaa" })
        self:wire(first + WIDTH, lane, stop.bend, lane)
      else
        self:wire(turn, lane, stop.bend, lane)
      end
      self:wire(stop.bend, lane, stop.bend, stop.y)
      n = n + 1
    end
  end
  return stop
end

-- Calls `fn` for each choice of a chapter's entry. An entry is an id, a table with the `id` and `labels` of our own for
-- options without a text, or a table with `ways`.
local function calls(entry, fn)
  if type(entry) == "string" then return fn(entry) end
  if entry.id then return fn(entry.id, entry) end
  for _, w in ipairs(entry.ways) do
    for _, choice in ipairs(w.choices) do
      calls(choice, fn)
    end
  end
end

-- `story` is the list of Player.Story for `episode` and `chapters` the episode's file in story/. `ran` tells whether a
-- dialog node ran, and `asked` gives the later episodes that ask for it.
return function(episode, story, chapters, ran, asked)
  local chart = new()
  chart.episode, chart.asked = episode, asked
  local byId, chapterOf = {}, {}
  for _, c in ipairs(story) do
    byId[c.id] = c
  end
  local reached = 0
  for i, chapter in ipairs(chapters) do
    for _, entry in ipairs(chapter.choices) do
      calls(entry, function(id, own)
        local c = byId[id]
        if not c then return end
        if own then
          c.question = own.question or c.question
          for n, o in ipairs(c.options) do
            if o.text == "" then o.text = own.labels and own.labels[n] or "" end
          end
        end
        chapterOf[c.dialog] = math.max(chapterOf[c.dialog] or 0, i)
        if c.taken then reached = i end
      end)
    end
  end

  -- The way of a split that was played, or nil.
  local function played(ways)
    for i, w in ipairs(ways) do
      local c = w.after and byId[w.after[1]]
      if c and c.taken == w.after[2] then return i end
      for _, node in ipairs(w.when or {}) do
        if ran(node) then return i end
      end
    end
  end

  for i, chapter in ipairs(chapters) do
    for _, entry in ipairs(chapter.choices) do
      if type(entry) == "table" and entry.ways and played(entry.ways) then reached = math.max(reached, i) end
    end
  end

  -- The first save of a chapter's choices, from which the chapter plays again, and its picture.
  local function saveOf(chapter)
    local save, picture
    for _, entry in ipairs(chapter.choices) do
      calls(entry, function(id)
        local c = byId[id]
        if c and c.save and not save then save = c.save end
        if c and c.picture and not picture then picture = c.picture end
      end)
    end
    return save, picture
  end

  local from
  for i, chapter in ipairs(chapters) do
    local known, start = i <= reached, chart.x
    local save, picture = saveOf(chapter)
    -- The chapters after this one that ask for a choice again.
    local function later(readers)
      local best
      for _, dialog in ipairs(readers) do
        local n = chapterOf[dialog]
        if n and n > i and (not best or n < best) then best = n end
      end
      if not best then return nil end
      return best <= reached and "Comes back later: " .. chapters[best].title or "Comes back later"
    end
    local function draw(before, middle, entry)
      local c = byId[type(entry) == "string" and entry or entry.id]
      if not c then return before end
      if known and c.taken then return chart:choice(before, middle, c, i, later) end
      return chart:unknown(before, middle, known, i, save)
    end
    for _, entry in ipairs(chapter.choices) do
      if type(entry) == "string" or entry.id then
        from = draw(from, MIDDLE, entry)
      else
        local at = known and played(entry.ways)
        if at then
          from = chart:split(from, entry.ways, at, i, draw, save)
        else
          from = chart:unknown(from, MIDDLE, known, i, save)
        end
      end
    end
    if chart.x == start then from = chart:unknown(from, MIDDLE, known, i, save) end
    add(chart.bands, {
      x = start - 80, width = chart.x - start, room = chart.x - start - 64,
      color = i % 2 == 0 and "#22ffffff" or "#0cffffff", title = known and chapter.title or "???",
      ink = known and "#ffffff" or "#777777",
    })
    add(chart.strip, {
      title = known and chapter.title or "???", ink = known and "#ffffff" or "#777777",
      at = start + (chart.x - start) / 2, picture = known and picture or nil, number = tostring(i),
    })
  end
  for _, list in ipairs { chart.glow, chart.lit } do
    for _, l in ipairs(list) do
      add(chart.lines, l)
    end
  end
  chart.width, chart.height, chart.reached = chart.x - 80, TALL, reached
  return chart
end
