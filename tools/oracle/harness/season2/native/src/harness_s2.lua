-- harness_s2.lua: S2's overlay on S1's harness.lua (tools/oracle/harness/
-- native/src/harness.lua). The S2 harness DLL loads harness.lua, then calls
-- this chunk with its table H; it replaces the entries whose game Lua changed
-- in S2 and returns H. Everything else (JSON, run/truthy/call, agents,
-- chores, events, lines, scenes) is S1's code unchanged.
--
-- S2 changes covered here:
--   * the debug menu (DebugMenu.lua): buttons live in
--     mSubMenus["ui_debug_buttonParent"].buttonInfo, not mButtonInfo;
--   * the dialog UI: DialogChoices.lua replaces GameDialog.lua (same locals
--     mMappedChoices / mDefaultChoice / mChoices / mScene / mChoiceIndex,
--     other functions to reach them through).

local H = ...

local G = function(name) return rawget(_G, name) end
local pack = function(...) return { n = select("#", ...), ... } end
local unpackn = function(t) return (table.unpack or unpack)(t, 1, t.n or #t) end

local function try(fname, ...)
  local f = G(fname)
  if type(f) ~= "function" then return nil end
  local r = pack(pcall(f, ...))
  if not r[1] then return nil end
  return select(2, unpackn(r))
end

local upvalue = H.upvalue

-- An agent's name (only ever called on agents: mChoices holds AgentFind results).
local function agent_name(a)
  if a == nil then return nil end
  if type(a) == "string" then return a end
  local ok, n = pcall(G("AgentGetName"), a)
  return ok and n or nil
end

H.season = 2

-- Whether the input map `name` ("Dialog" or "Dialog.imap") is active: a
-- dialog's buttons take clicks only once DialogChoices.lua's EnableInput
-- activated Dialog.imap, some frames after the choices show.
function H.imap_active(name)
  if not string.find(name, "%.imap$") then name = name .. ".imap" end
  for _, n in ipairs(try("InputMapperGetActiveMapperNames") or {}) do
    if n == name then return true end
  end
  return false
end

-- Whether list t holds v.
function H.contains(t, v)
  for _, x in ipairs(t or {}) do if x == v then return true end end
  return false
end

---------------------------------------------------------------------------
-- Dialog (DialogChoices.lua)
---------------------------------------------------------------------------

-- DialogChoices.lua's file locals, as upvalues of its global functions.
local dc_functions = { "Dialog_ActivateChoice", "Dialog_ActivateDefaultChoice", "Dialog_OnChoicesAvailable", "Dialog_IsChoiceExhausted", "Dialog_OnRollOn", "Dialog_OnMouseL", "Dialog_Init" }
local function dc(name)
  for _, f in ipairs(dc_functions) do
    local v = upvalue(f, name)
    if v ~= nil then return v end
  end
end
H.dc = dc

local function choice_text(c, default)
  if type(c) ~= "table" then return nil end
  local t = c["Choice Display Text"]
  -- SetChoices (DialogChoices.lua): no display text → "..." for the
  -- default choice, else the first line.
  if t == nil then
    if c == default then return "..." end
    t = c["First Line"]
  end
  if t == "" then t = "This choice is blank!" end
  return t
end

-- The choices on screen by button index (mMappedChoices: the index
-- Dialog_ActivateChoice takes, and the button ui_dialog_mouse<i> in cursor
-- mode). A choice counts as shown while its button agent (mChoices[i]) is
-- shown in a shown ui_dialog scene; `all` lists the mapped ones too.
function H.choices(all)
  local mapped = dc("mMappedChoices")
  if type(mapped) ~= "table" then return {} end
  local default = dc("mDefaultChoice")
  local buttons = dc("mChoices") or {}
  local scene = dc("mScene")
  local sceneShown = scene ~= nil and not try("SceneIsHidden", scene)
  local out = {}
  for i = 1, 8 do
    local c = mapped[i]
    if c then
      local b = buttons[i]
      local shown = sceneShown and b ~= nil and try("AgentIsHidden", b) == false
      if shown or all then
        out[#out + 1] = {
          index = i, text = choice_text(c, default), default = (c == default) or nil, shown = shown,
          button = agent_name(b), id = c["Choice ID"], objectId = c["Choice Object ID"],
        }
      end
    end
  end
  return out
end

function H.dialog()
  local id = try("Dialog_GetCurrentID")
  local r = { id = id, mode = try("Game_GetMode") }
  if id then
    r.running = try("DlgIsRunning", id)
    r.node = try("DlgGetCurrentNode", id)
  end
  r.choices = H.choices()
  r.active = dc("mDialogChoices") ~= nil
  r.lastChoice = dc("mChoiceIndex")
  return r
end

---------------------------------------------------------------------------
-- The shipped debug menu (DebugMenu.lua, S2 layout)
---------------------------------------------------------------------------

local kButtonParent = "ui_debug_buttonParent"

local function button_info()
  local menus = upvalue("DebugMenu_AddButton", "mSubMenus")
  if type(menus) ~= "table" or type(menus[kButtonParent]) ~= "table" then return nil end
  return menus[kButtonParent].buttonInfo
end

-- The current project's debug buttons (Episode_Init's DebugMenu_AddButton calls).
function H.debug_buttons()
  local info = button_info()
  local out = {}
  if type(info) ~= "table" then return out end
  for i, b in ipairs(info) do
    out[#out + 1] = { index = i, text = b.Text, script = b.Script, command = type(b.Command) == "string" and b.Command or nil }
  end
  return out
end

function H.debug_count()
  local info = button_info()
  return type(info) == "table" and #info or 0
end

-- Presses a debug button (by its text or index) as DebugMenu_OnPressButton
-- does with the menu open: ExecuteCommand (a string through DoString, a
-- function called with the button), then the script.
--
-- First it applies the S1 choices (PersistentLogic_SetGameLogic: the
-- "Episode 10x - ..." logic keys from the save's event log). In S2's release
-- build the project switch runs EpisodeBoot, which loads the episode's first
-- script (Ep201: PreviouslyOnMC201.lua), whose scene function applies them;
-- whether that happened before the button's LoadScript depended on how fast
-- the recap loaded, so the treasure room's banners and Jesse's armor
-- differed from launch to launch [ORACLE s2b 2026-11-02: three launches,
-- "Episode 103 - Chose Magnus" false/false/true]. Applying them here makes
-- a debug start the same every time and the same as a new game's.
function H.debug_press(which)
  local info = button_info()
  if type(info) ~= "table" then error("no debug menu in this state") end
  local b
  for i, x in ipairs(info) do
    if i == which or x.Text == which then b = x break end
  end
  if not b then error("no debug button " .. tostring(which)) end
  local applied = false
  if try("SubProject_IsEpisode") and type(G("PersistentLogic_SetGameLogic")) == "function" then
    applied = G("PersistentLogic_SetGameLogic")() ~= false
  end
  local cmd = b.Command
  if type(cmd) == "function" then cmd(b)
  elseif type(cmd) == "string" and cmd ~= "" then G("DoString")(cmd) end
  local script = b.Script
  if script and script ~= "" then
    try("InputMapperDeactivate", "Debug")
    try("CursorHide", true, "ui_debug")
    local cb = G("Callback_DebugMenuLoadScript")
    if cb then cb:Run(script) end
    G("LoadScript")(G("FileSetExtension")(script, "lua"))
  end
  return { text = b.Text, script = script, command = type(cmd) == "string" and cmd or nil, s1Choices = applied }
end

---------------------------------------------------------------------------
-- Input with an agent
---------------------------------------------------------------------------

-- A mouse click "on" an agent through the game's own InputMapperQueueEvent
-- (0x1404bdc40 → 0x140292810: code, type, cursor x, y, the agent,
-- controller 4). The binding takes only codes 1..0x519 [EXE 0x1404bdd06],
-- so the window's left button 0x1080 is sent as what the enqueue fans it out
-- to: kEventCodeMouseL 0x330 then kEventCodeConfirm 0x300 (right: 0x331,
-- 0x301), as S1's H.click. A dialog button reacts to MouseL's end
-- (Dialog_OnMouseL → Buttons_OnPress/OnRelease on event.agent).
function H.click(agent, button, action)
  local codes = (button == "right") and { 0x331, 0x301 } or { 0x330, 0x300 }
  local kinds = (action == "down") and { 0 } or (action == "up") and { 1 } or { 0, 1 }
  local q = G("InputMapperQueueEvent")
  local a = agent
  if type(agent) == "string" then a = G("AgentFind")(agent) end
  for _, kind in ipairs(kinds) do
    for _, code in ipairs(codes) do q(code, kind, a) end
  end
  return { agent = agent, codes = codes, kinds = kinds }
end

return H
