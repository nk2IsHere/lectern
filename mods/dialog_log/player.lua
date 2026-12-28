-- The log and its screen. init.lua sends the lines and the saves of the running game.
local Player = ...
local log = Player.Require("log.lua")

local SCREEN = "main"
-- The most options of a choice that the screen has room for.
local OPTIONS = 6

local function set(item, key, value)
  Player.SetItem(SCREEN, item, key, value)
end

local function row(n, values)
  local item = "entries#" .. n
  for _, key in ipairs { "kind", "who", "text", "color", "gap", "note" } do
    set(item, key, values[key])
  end
  for i = 1, OPTIONS do
    local text = values.options and values.options[i]
    set(item, "o" .. i, text and (text ~= "" and text or "…"))
    set(item, "s" .. i, text and (i == values.option and "taken" or "other"))
  end
end

-- The entries and the choices that the last call put into the screen.
local shown, stops = 0, 0

local function show()
  local list = log.entries()
  local most, choices = math.min(#list, Player.Option("lines")), 0
  -- The list counts from the bottom, where the latest entry is.
  for i = 1, most do
    local e, before = list[#list - i + 1], i < most and list[#list - i] or nil
    -- The speaker of several lines shows beside the first one.
    local again = before and e.kind == "line" and before.kind == "line" and e.who == before.who
    if e.kind == "choice" then
      choices = choices + 1
      set("choices#" .. choices, "at", i)
    end
    row(i, {
      kind = e.kind, who = not again and e.who or nil, text = e.text, color = e.color, options = e.options,
      option = e.option, note = e.kind == "choice" and (e.note or "") or nil,
      gap = not before and 0 or again and 6 or e.kind == "scene" and 44 or 24,
    })
  end
  for i = most + 1, shown do
    row(i, {})
  end
  for i = choices + 1, stops do
    set("choices#" .. i, "at", nil)
  end
  shown, stops = most, choices
  set("head", "empty", most == 0 and "Nobody has said anything yet." or nil)
end

Player.PauseEntry("Dialog Log", SCREEN)
Player.Action("open", "Dialog Log", "l")
Player.On("action", function(id)
  if id == "open" then Player.Pause(SCREEN) end
end)

Player.OnInput(SCREEN, function(item, action)
  if action == "open" then show() end
end)

Player.On("session", function(s)
  log.open(s.playthrough, s.episode)
end)
Player.On("sessionEnd", log.close)
Player.On("copied", log.copied)
Player.On("choice", log.choice)
Player.On("note", log.note)

Player.On("message", function(name, value)
  if name == "line" then log.line(value) end
  if name == "save" then log.save(value) end
end)
