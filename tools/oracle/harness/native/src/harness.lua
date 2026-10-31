-- harness.lua: the exe harness's helper library, loaded into the game's own
-- Lua state (S1 GameApp.exe, Lua 5.2.3 with float32 numbers) by the harness
-- DLL and kept in the registry under "mcsm.harness" (never a global: the game
-- errors on global creation). Every entry point answers with one JSON text
-- {"ok":true,"result":...} or {"ok":false,"error":"..."}.
--
-- Add a function H.<name> here and it is callable from the Mac as
--   dart tools/oracle/harness.dart h <name> [json args...]
-- It runs on the main state between frames (no Yield); use H.dostring for code
-- that must run as a script thread, as the game's own DoString does.

local H = {}

local G = function(name) return rawget(_G, name) end
local sfmt, sbyte, schar, ssub, sgsub = string.format, string.byte, string.char, string.sub, string.gsub
local tconcat, mfloor, mhuge = table.concat, math.floor, math.huge
local pack = function(...) return { n = select("#", ...), ... } end
local unpackn = function(t) return (table.unpack or unpack)(t, 1, t.n or #t) end

---------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------

local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function jstr(s)
  return '"' .. sgsub(s, '[%c"\\]', function(c) return escapes[c] or sfmt("\\u%04x", sbyte(c)) end) .. '"'
end

local function jnum(x)
  if x ~= x then return '"nan"' end
  if x == mhuge then return '"inf"' end
  if x == -mhuge then return '"-inf"' end
  if x == mfloor(x) and x > -1e9 and x < 1e9 then return sfmt("%d", x) end
  -- 9 significant digits round-trip a float32 exactly.
  return sfmt("%.9g", x)
end

local encode

-- Engine objects are tables {__ScriptObject = ud}: agents have no metatable
-- and carry mProps; handles (chores, dialogs, property sets, ...) have one.
-- Only ever ask AgentGetName about agents: the engine binding assumes one
-- (a dialog handle passed to it crashed the game).
local function object_name(t)
  if type(t) ~= "table" or rawget(t, "__ScriptObject") == nil then return nil end
  if getmetatable(t) == nil and rawget(t, "mProps") ~= nil then
    local ok, n = pcall(G("AgentGetName"), t)
    if ok and type(n) == "string" then return "agent", n end
    return "agent", nil
  end
  local ok, n = pcall(G("ResourceGetName"), t)
  if ok and type(n) == "string" then return "resource", n end
  return "object", nil
end

-- Engine userdata: Vector3 (x, y, z) or anything with a __tostring.
local function jud(v)
  local ok, x, y, z = pcall(function() return v.x, v.y, v.z end)
  if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
    return sfmt('{"x":%s,"y":%s,"z":%s}', jnum(x), jnum(y), jnum(z))
  end
  local oks, s = pcall(tostring, v)
  return sfmt('{"$userdata":%s}', jstr(oks and s or "?"))
end

local function jtable(t, depth, seen)
  if seen[t] then return '"$cycle"' end
  if rawget(t, "__ScriptObject") ~= nil then
    local kind, name = object_name(t)
    if name then return sfmt('{"$%s":%s}', kind, jstr(name)) end
    return '{"$object":true}'
  end
  if depth <= 0 then return '"$table"' end
  seen[t] = true
  local n, count = #t, 0
  for _ in pairs(t) do count = count + 1 end
  local out = {}
  if n > 0 and count == n then
    for i = 1, n do out[i] = encode(rawget(t, i), depth - 1, seen) end
    seen[t] = nil
    return "[" .. tconcat(out, ",") .. "]"
  end
  for k, v in pairs(t) do
    local key = type(k) == "string" and k or tostring(k)
    out[#out + 1] = jstr(key) .. ":" .. encode(v, depth - 1, seen)
  end
  seen[t] = nil
  if #out == 0 then return "[]" end
  return "{" .. tconcat(out, ",") .. "}"
end

encode = function(v, depth, seen)
  local t = type(v)
  if v == nil then return "null"
  elseif t == "boolean" then return v and "true" or "false"
  elseif t == "number" then return jnum(v)
  elseif t == "string" then return jstr(v)
  elseif t == "table" then return jtable(v, depth or 4, seen or {})
  elseif t == "userdata" then return jud(v)
  else return sfmt('"$%s"', t) end
end
H.encode = encode

-- A small JSON decoder for command arguments.
local function decode(s)
  local i, depth = 1, 0
  local function ws() i = string.find(s, "[^ \t\r\n]", i) or (#s + 1) end
  local value
  local function str()
    local out, j = {}, i + 1
    while true do
      local c = ssub(s, j, j)
      if c == '"' then i = j + 1; return tconcat(out) end
      if c == "" then error("unterminated string") end
      if c == "\\" then
        local e = ssub(s, j + 1, j + 1)
        local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
        if e == "u" then
          local code = tonumber(ssub(s, j + 2, j + 5), 16)
          if code < 128 then out[#out + 1] = schar(code)
          elseif code < 2048 then out[#out + 1] = schar(192 + mfloor(code / 64), 128 + code % 64)
          else out[#out + 1] = schar(224 + mfloor(code / 4096), 128 + mfloor(code / 64) % 64, 128 + code % 64) end
          j = j + 6
        else
          out[#out + 1] = map[e] or e
          j = j + 2
        end
      else
        out[#out + 1] = c
        j = j + 1
      end
    end
  end
  value = function()
    ws()
    local c = ssub(s, i, i)
    if c == "{" then
      local t = {}
      depth = depth + 1
      i = i + 1; ws()
      if ssub(s, i, i) == "}" then i = i + 1; depth = depth - 1; return t end
      while true do
        ws(); local k = str(); ws()
        i = i + 1 -- ':'
        t[k] = value(); ws()
        local d = ssub(s, i, i); i = i + 1
        if d == "}" then depth = depth - 1; return t end
      end
    elseif c == "[" then
      -- The top-level array (a command's argument list) keeps its length in
      -- `n`, so nil arguments survive unpacking.
      local top, t, n = depth == 0, {}, 0
      depth = depth + 1
      i = i + 1; ws()
      if ssub(s, i, i) == "]" then
        i = i + 1; depth = depth - 1
        if top then t.n = 0 end
        return t
      end
      while true do
        n = n + 1
        t[n] = value(); ws()
        local d = ssub(s, i, i); i = i + 1
        if d == "]" then
          depth = depth - 1
          if top then t.n = n end
          return t
        end
      end
    elseif c == '"' then return str()
    elseif ssub(s, i, i + 3) == "true" then i = i + 4; return true
    elseif ssub(s, i, i + 4) == "false" then i = i + 5; return false
    elseif ssub(s, i, i + 3) == "null" then i = i + 4; return nil
    else
      local num = string.match(s, "^-?[%d.]+[eE]?[-+]?%d*", i)
      i = i + #num
      return tonumber(num)
    end
  end
  return value()
end
H.decode = decode

local function okjson(result, depth)
  return '{"ok":true,"result":' .. encode(result, depth or 6) .. "}"
end
local function errjson(e)
  return '{"ok":false,"error":' .. jstr(tostring(e)) .. "}"
end
-- The game's debug.traceback returns "" (lua-runtime.md, 0x511900), so the
-- error handler lists the frames itself.
local traceback = function(e)
  local where = {}
  for level = 2, 12 do
    local ok, info = pcall(debug.getinfo, level, "Sl")
    if not ok or not info then break end
    where[#where + 1] = tostring(info.short_src) .. ":" .. tostring(info.currentline)
  end
  return tostring(e) .. (#where > 0 and (" [" .. tconcat(where, " < ") .. "]") or "")
end

---------------------------------------------------------------------------
-- Entry points the DLL calls
---------------------------------------------------------------------------

-- Chunks from the Mac see the globals plus `H` (this library); globals they
-- set go to _G as usual.
local chunk_env = setmetatable({}, {
  __index = function(_, k) if k == "H" then return H end return _G[k] end,
  __newindex = _G,
})

-- Runs a chunk; the result is the list of its returned values.
function H.run(code)
  local f, err = load(code, "=harness", "t", chunk_env)
  if not f then return errjson(err) end
  local r = pack(xpcall(f, traceback))
  if not r[1] then return errjson(r[2]) end
  local vals = { n = r.n - 1 }
  for k = 2, r.n do vals[k - 1] = r[k] end
  local out = {}
  for k = 1, vals.n do out[k] = encode(vals[k], 6) end
  return '{"ok":true,"result":[' .. tconcat(out, ",") .. "]}"
end

-- An expression (or a chunk with its own return): its value, or null when falsy.
function H.truthy(expr)
  local f = load("return (" .. expr .. ")", "=wait", "t", chunk_env) or load(expr, "=wait", "t", chunk_env)
  if not f then return errjson("cannot compile: " .. expr) end
  local ok, v = xpcall(f, traceback)
  if not ok then return errjson(v) end
  if not v then return okjson(nil) end
  return okjson(v, 3)
end

-- H[name](args...) with JSON arguments.
function H.call(name, argsJson)
  local f = rawget(H, name)
  if type(f) ~= "function" or name == "call" or name == "run" or name == "truthy" then
    return errjson("no harness function " .. tostring(name))
  end
  local okd, args = pcall(decode, argsJson)
  if not okd then return errjson("bad arguments: " .. tostring(args)) end
  local r = pack(xpcall(function() return f(unpackn(args)) end, traceback))
  if not r[1] then return errjson(r[2]) end
  return okjson(r[2], 7)
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function try(fname, ...)
  local f = G(fname)
  if type(f) ~= "function" then return nil end
  local r = pack(pcall(f, ...))
  if not r[1] then return nil end
  return select(2, unpackn(r))
end

local function vec(v)
  if v == nil then return nil end
  local ok, x, y, z = pcall(function() return v.x, v.y, v.z end)
  if ok and type(x) == "number" then return { x, y, z } end
  return nil
end

local function quat(q)
  if q == nil then return nil end
  local ok, x, y, z, w = pcall(function() return q.x, q.y, q.z, q.w end)
  if ok and type(x) == "number" then return { x, y, z, w } end
  return nil
end

local function name_of(obj)
  if obj == nil then return nil end
  if type(obj) == "string" then return obj end
  local _, n = object_name(obj)
  return n
end

-- The game's upvalue `upname` of the global function `fname` (debug library).
function H.upvalue(fname, upname)
  local f = G(fname)
  if type(f) ~= "function" then return nil end
  for i = 1, 255 do
    local n, v = debug.getupvalue(f, i)
    if n == nil then return nil end
    if n == upname then return v end
  end
end
local upvalue = H.upvalue

-- A global (dotted paths allowed: "Game.mode").
function H.get(path)
  local v = _G
  for part in string.gmatch(path, "[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = rawget(v, part)
  end
  return v
end

function H.dostring(code)
  local ds = G("DoString")
  return pack(ds(code))
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

function H.frame()
  return { frame = try("GetFrameNumber"), time = try("GetTotalTime"), dt = try("GetFrameTime"), project = try("SubProject_GetCurrent") }
end

function H.scenes()
  local out = {}
  local names = try("SceneGetActiveSceneNames", true) or {}
  for i, name in ipairs(names) do
    local cam = try("SceneGetCamera", name)
    out[#out + 1] = {
      name = name,
      hidden = try("SceneIsHidden", name),
      camera = name_of(cam),
      timeScale = try("SceneGetTimeScale", name),
    }
  end
  return out
end

-- The agents of a scene as tables (falls back to names).
local function scene_agents(scene)
  local list = try("SceneGetAgents", scene)
  if type(list) == "table" then
    local out = {}
    for _, a in pairs(list) do out[#out + 1] = a end
    return out
  end
  return try("SceneGetAgentNames", scene) or {}
end

local function agent_row(a, scene)
  return {
    name = name_of(a),
    scene = scene,
    hidden = try("AgentIsHidden", a),
    position = vec(try("AgentGetWorldPos", a)),
    rotation = quat(try("AgentGetWorldRotQuat", a)),
    localPosition = vec(try("AgentGetPos", a)),
    parent = name_of(try("AgentGetParent", a)),
  }
end

-- agents([scene], [pattern]): every agent of the active scenes (or one),
-- optionally only names matching a Lua pattern.
function H.agents(scene, pattern)
  local out = {}
  local scenes = scene and { scene } or (try("SceneGetActiveSceneNames", true) or {})
  for _, s in ipairs(scenes) do
    for _, a in ipairs(scene_agents(s)) do
      local n = name_of(a)
      if not pattern or (n and string.find(n, pattern)) then
        out[#out + 1] = agent_row(a, s)
      end
    end
  end
  return out
end

function H.agent(name)
  if not try("AgentExists", name) then return nil end
  local r = agent_row(name, name_of(try("AgentGetScene", name)))
  r.properties = nil
  return r
end

-- A controller's chore name. A chore with a master cut plays the cut, an
-- embedded chore with no name of its own (ResourceGetName gives nil), so
-- its file's name comes from ChoreGetBaseChore [ORACLE 2026-10-31, Wine
-- oracle: Ep106 swamp freerun_tilingStage*]. `cut` is true for those.
local function chore_name(c)
  local chore = try("ControllerGetChore", c)
  if chore == nil then return nil end
  local n = name_of(chore)
  if n then return n, false end
  return name_of(try("ChoreGetBaseChore", chore)), true
end

-- Every controller reachable from the agents of the active scenes.
function H.chores(scene)
  local seen, out = {}, {}
  local scenes = scene and { scene } or (try("SceneGetActiveSceneNames", true) or {})
  for _, s in ipairs(scenes) do
    for _, a in ipairs(scene_agents(s)) do
      local an = name_of(a)
      for _, c in pairs(try("AgentGetControllers", a) or {}) do
        local row = seen[c]
        if not row then
          local name, cut = chore_name(c)
          row = {
            name = name,
            master_cut = cut,
            time = try("ControllerGetTime", c),
            length = try("ControllerGetLength", c),
            priority = try("ControllerGetPriority", c),
            contribution = try("ControllerGetContribution", c),
            playing = try("ControllerIsPlaying", c),
            paused = try("ControllerIsPaused", c),
            looping = try("ControllerIsLooping", c),
            agents = {},
          }
          seen[c] = row
          out[#out + 1] = row
        end
        row.agents[#row.agents + 1] = an
      end
    end
  end
  return out
end

-- GameDialog.lua's file locals, found as upvalues of its global functions
-- (a function only captures the locals it uses).
local gd_functions = { "Dialog_ActivateChoice", "Dialog_ActivateDefaultChoice", "Dialog_OnRollOn", "Dialog_OnChoicesAvailable", "Dialog_IsChoiceExhausted", "Dialog_GetCurrentID" }
local function gd(name)
  for _, f in ipairs(gd_functions) do
    local v = upvalue(f, name)
    if v ~= nil then return v end
  end
end

-- The time of the first controller on `agent` whose chore name contains
-- `pattern` (a plain substring), e.g. a master chore's time. A chore that
-- plays its master cut matches by its file's name (chore_name).
function H.controller_time(agent, pattern)
  for _, c in pairs(try("AgentGetControllers", agent) or {}) do
    local n = chore_name(c)
    if n and string.find(n, pattern, 1, true) then return try("ControllerGetTime", c) end
  end
end

-- The dialog GameDialog.lua runs, its node, and the choices on screen.
function H.dialog()
  local id = try("Dialog_GetCurrentID")
  local r = { id = id, mode = try("Game_GetMode") }
  if id then
    r.running = try("DlgIsRunning", id)
    r.node = try("DlgGetCurrentNode", id)
    r.dialog = name_of(try("DlgGetCurrentDialog", id))
  end
  r.choices = H.choices()
  r.lastChoice = gd("mChoiceIndex")
  return r
end

local function choice_text(c)
  if type(c) ~= "table" then return nil end
  local t = c["Choice Display Text"]
  if t == nil or t == "" then t = c["First Line"] end
  return t
end

-- The choices on screen by button index (GameDialog.lua's mMappedChoices: the
-- index Dialog_ActivateChoice takes). mMappedChoices outlives the choice, so a
-- choice counts as shown only while its button agent (mChoices[i]) is shown.
function H.choices(all)
  local mapped = gd("mMappedChoices")
  if type(mapped) ~= "table" then return {} end
  local default = gd("mDefaultChoice")
  local buttons = gd("mChoices") or {}
  local scene = gd("mScene")
  local sceneShown = scene ~= nil and not try("SceneIsHidden", scene)
  local out = {}
  for i = 1, 8 do
    local c = mapped[i]
    if c then
      local text = choice_text(c)
      -- GetChoiceText (GameDialog.lua): a default choice without display text shows "...".
      if c["Choice Display Text"] == nil and c == default then text = "..." end
      local b = buttons[i]
      local shown = sceneShown and b ~= nil and try("AgentIsHidden", b) == false
      if shown or all then
        out[#out + 1] = { index = i, text = text, default = (c == default) or nil, shown = shown, id = c["Choice ID"], objectId = c["Choice Object ID"] }
      end
    end
  end
  return out
end

-- Picks choice button i the way its release does: DoString("Dialog_ActivateChoice( i );").
function H.choose(i)
  return H.dostring("Dialog_ActivateChoice( " .. tostring(i) .. " );")
end

function H.state(opts)
  opts = opts or {}
  local r = H.frame()
  r.scenes = H.scenes()
  r.bottomScene = name_of(try("SceneGetBottomScene"))
  if r.bottomScene then r.camera = name_of(try("SceneGetCamera", r.bottomScene)) end
  r.dialog = H.dialog()
  if opts.agents ~= false then r.agents = H.agents(opts.scene, opts.pattern) end
  if opts.chores ~= false then r.chores = H.chores(opts.scene) end
  return r
end

---------------------------------------------------------------------------
-- Input with an agent
---------------------------------------------------------------------------

-- A mouse click "on" an agent, through the game's own InputMapperQueueEvent
-- (0x75a640: code, type, agent; queued at cursor 0 with controller 4, where
-- the OS path gives −1). The left button arrives as 0x330 then 0x300, the
-- right as 0x331 then 0x301, as the enqueue remap fans 0x1080/0x1081 out
-- [REPORT-input]. action: "press" (begin and end), "down" or "up".
function H.click(agent, button, action)
  local codes = (button == "right") and { 0x331, 0x301 } or { 0x330, 0x300 }
  local kinds = (action == "down") and { 0 } or (action == "up") and { 1 } or { 0, 1 }
  local q = G("InputMapperQueueEvent")
  for _, kind in ipairs(kinds) do
    for _, code in ipairs(codes) do q(code, kind, agent) end
  end
  return { agent = agent, codes = codes, kinds = kinds }
end

---------------------------------------------------------------------------
-- Events from the Lua side (the DLL drains them after each frame while
-- events are subscribed or logged, and adds frame and time)
---------------------------------------------------------------------------

local queue = {}

-- Queues an event table ({type = ..., ...}); user code may call it too.
function H.emit(ev)
  if #queue < 10000 then queue[#queue + 1] = ev end
end

-- Subtitle lines as the player's events.jsonl has them (line_start/line_end
-- with id, agent, text). Subtitle.lua registers its callbacks by name
-- (SubtitleSetCreateCallback("Subtitle_OnCreate"), which resolves the global
-- at once); while events are on, the harness registers wrappers that log the
-- line and call the game's own function.
local function hook_lines()
  local set_create, set_destroy = G("SubtitleSetCreateCallback"), G("SubtitleSetDestroyCallback")
  if not set_create or type(rawget(_G, "Subtitle_OnCreate")) ~= "function" then return end
  if rawget(_G, "mcsm_Subtitle_OnCreate") == nil then
    rawset(_G, "mcsm_Subtitle_OnCreate", function(id, ...)
      H.emit({ type = "line_start", id = id, agent = try("SubtitleGetAgentName", id), text = try("SubtitleGetText", id), langres = try("SubtitleGetLangResID", id),
        dlg = try("SubtitleGetDlgInstanceID", id), dialog = try("Dialog_GetCurrentID"), ambient = try("Dialog_GetAmbient"), background = try("Dialog_GetBackground") })
      return G("Subtitle_OnCreate")(id, ...)
    end)
    rawset(_G, "mcsm_Subtitle_OnDestroy", function(id, ...)
      H.emit({ type = "line_end", id = id })
      local f = G("Subtitle_OnDestroy")
      if f then return f(id, ...) end
    end)
  end
  set_create("mcsm_Subtitle_OnCreate")
  if set_destroy then set_destroy("mcsm_Subtitle_OnDestroy") end
end

-- nil until the first drain in this Lua state: the scenes open then are
-- reported with initial = true (they were open before events were on).
local last_scenes
local function scene_events()
  local now = {}
  for _, n in ipairs(try("SceneGetActiveSceneNames", true) or {}) do now[n] = true end
  local initial = last_scenes == nil or nil
  last_scenes = last_scenes or {}
  for n in pairs(now) do if not last_scenes[n] then H.emit({ type = "scene_open", scene = n, initial = initial }) end end
  for n in pairs(last_scenes) do if not now[n] then H.emit({ type = "scene_close", scene = n }) end end
  last_scenes = now
end

-- Called by the DLL after each frame while events are on: the queued events.
function H.drain()
  hook_lines()
  scene_events()
  if #queue == 0 then return {} end
  local q = queue
  queue = {}
  return q
end

---------------------------------------------------------------------------
-- The shipped debug menu (DebugMenu.lua)
---------------------------------------------------------------------------

-- The current project's debug buttons (DebugMenu.lua's mButtonInfo).
function H.debug_buttons()
  local info = upvalue("DebugMenu_AddButton", "mButtonInfo")
  local out = {}
  if type(info) ~= "table" then return out end
  for i, b in ipairs(info) do
    out[#out + 1] = { index = i, text = b.Text, script = b.Script, command = type(b.Command) == "string" and b.Command or nil }
  end
  return out
end

-- Presses a debug button (by its text or index) as DebugMenu_OnPressButton
-- does with the menu open: its command through DoString, then the script.
function H.debug_press(which)
  local info = upvalue("DebugMenu_AddButton", "mButtonInfo")
  if type(info) ~= "table" then error("no debug menu in this state") end
  local b
  for i, x in ipairs(info) do
    if i == which or x.Text == which then b = x break end
  end
  if not b then error("no debug button " .. tostring(which)) end
  local cmd = b.Command
  if type(cmd) == "function" then cmd()
  elseif type(cmd) == "string" and cmd ~= "" then G("DoString")(cmd) end
  local script = b.Script
  if script and script ~= "" then
    try("InputMapperDeactivate", "Debug")
    try("CursorHide", true)
    local cb = G("Callback_DebugMenuLoadScript")
    if cb then cb:Run(script) end
    G("LoadScript")(G("FileSetExtension")(script, "lua"))
  end
  return { text = b.Text, script = script, command = type(cmd) == "string" and cmd or nil }
end

-- Switches project as the debug menu's project buttons do (a ResetGame).
function H.switch(project)
  G("SubProject_Switch")(project)
  return project
end

function H.project()
  return try("SubProject_GetCurrent")
end

return H
