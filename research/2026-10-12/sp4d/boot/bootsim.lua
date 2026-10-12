-- Research boot simulator (SP4d boot dossier). Runs the shipped boot bytecode in lua52f
-- against a modelled engine: property store from the shipped .prop data, resource sets
-- from the resdescs, platform = PC retail. Unmodelled engine calls are logged and return nil.
-- usage: lua52f bootsim.lua <simdir> <regtable.tsv> <trace.txt>
local SIM, REG, OUT = arg[1], arg[2], arg[3]
local trace = assert(io.open(OUT, "w"))
local function W(...) trace:write(table.concat({...}), "\n") end

---------------------------------------------------------------- formatting
local fmt
local function fmtv(v, depth)
  local t = type(v)
  if t == "string" then return string.format("%q", #v > 70 and v:sub(1, 70) .. "..." or v) end
  if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
  if t == "table" then
    if rawget(v, "__setname") then return "<props " .. v.__setname .. ">" end
    if rawget(v, "__container") then return "<container " .. (v.__container.__c or "?") .. ">" end
    if rawget(v, "__vec") then return string.format("V(%g,%g,%g)", v.x, v.y, v.z) end
    if rawget(v, "__thread") then return "<thread>" end
    if rawget(v, "__h") ~= nil then return "<handle " .. tostring(v.__h) .. ">" end
    if (depth or 0) < 1 then
      local parts, n = {}, 0
      for i, x in ipairs(v) do n = n + 1; if n > 6 then parts[#parts + 1] = "..."; break end parts[#parts + 1] = fmtv(x, 1) end
      return "{" .. table.concat(parts, ",") .. "}"
    end
    return "<table>"
  end
  return "<" .. t .. ">"
end
fmt = function(...)
  local a = {}
  for i = 1, select("#", ...) do a[i] = fmtv((select(i, ...))) end
  return table.concat(a, ", ")
end

---------------------------------------------------------------- data
local FILES = dofile(SIM .. "/files_index.lua")       -- lower name -> {setName...}
local SETDESC = dofile(SIM .. "/sets_data.lua")
local SETS = {}   -- lower setName -> {name, prio, mode, flags, enabled, logical, dest}
for _, d in ipairs(SETDESC) do
  local k = d.setName:lower()
  if not SETS[k] then
    SETS[k] = { name = d.setName, prio = d.prio, mode = d.mode, enabled = false, logical = d.logical, dest = d.dest,
      dynamic = d.mode ~= "constant", bootable = d.mode == "bootable", sticky = d.mode == "localization" }
  end
end
local function bootEnableConstants()
  for _, s in pairs(SETS) do s.enabled = (s.mode == "constant") end
end
bootEnableConstants()
-- created runtime resources (Create/CreateResource): lower name -> true
local CREATED = {}
local function fileVisible(name)
  local n = name:lower():gsub("^.*[/>\\]", "")
  if CREATED[n] then return true end
  local sets = FILES[n]
  if not sets then return false end
  for _, s in ipairs(sets) do
    local st = SETS[s:lower()]
    if st and st.enabled then return true end
  end
  return false
end

---------------------------------------------------------------- property store
local PS = {}           -- lower name -> set
local HANDLES = {}      -- set -> handle table
local PS_MT = {}
local function newSet(name, parents, flags)
  return { name = name, parents = parents or {}, keys = {}, order = {}, flags = flags or 0 }
end
local function defFromData(name, data)
  local s = newSet(name, {}, data.flags)
  for _, p in ipairs(data.parents) do s.parents[#s.parents + 1] = p end
  for _, k in ipairs(data.keys) do
    local v = k.v
    if type(v) == "table" and v.__ps then v = defFromData(name .. ":" .. k.n, v.__ps) ; v.embedded = true end
    s.keys[k.n:lower()] = { n = k.n, t = k.t, v = v }
    s.order[#s.order + 1] = k.n:lower()
  end
  return s
end
local function propName(name)
  name = name:gsub("^.*[/>]", "")
  if not name:find("%.[^.]*$") then name = name .. ".prop" end
  return name
end
local function getSet(name)
  local key = propName(name):lower()
  local s = PS[key]
  if s ~= nil then return s or nil end
  local f = io.open(SIM .. "/props/" .. key .. ".lua")
  if not f then PS[key] = false; return nil end
  f:close()
  s = defFromData(propName(name), dofile(SIM .. "/props/" .. key .. ".lua"))
  PS[key] = s
  return s
end
local function handleOf(s)
  if not s then return nil end
  local h = HANDLES[s]
  if not h then
    h = setmetatable({ __ScriptObject = true, __setname = s.name }, PS_MT)
    HANDLES[s] = h
    rawset(h, "__set", s)
  end
  return h
end
-- prefs: in-memory "prefs.prop" whose parent is project.prop (GameEngine::Initialize)
PS["prefs.prop"] = newSet("prefs.prop", { "project.prop" })
local PREFS = PS["prefs.prop"]

local function toSet(x)
  if x == nil then return nil end
  local t = type(x)
  if t == "string" or t == "number" then return getSet(tostring(x)) end
  if t == "table" then return rawget(x, "__set") end
  return nil
end
local function findKey(s, key, depth)
  if not s then return nil end
  local e = s.keys[key]
  if e then return e, s end
  if (depth or 0) > 20 then return nil end
  for _, p in ipairs(s.parents) do
    local e2, s2 = findKey(getSet(p), key, (depth or 0) + 1)
    if e2 then return e2, s2 end
  end
  return nil
end
local function keyName(k)
  if type(k) == "table" and rawget(k, "__sym") then return k.__sym:lower() end
  return tostring(k):lower()
end
local CONTAINER_MT = {}
local function containerOf(c)
  return setmetatable({ __container = c }, CONTAINER_MT)
end
local function toLua(e)
  local v = e.v
  if type(v) ~= "table" then return v end
  if v.parents and v.keys then return handleOf(v) end
  if v.__c then return containerOf(v) end
  if v.__vec then return { __vec = true, x = v.x, y = v.y, z = v.z } end
  if v.__enum then return v.v end
  if v.__sym then return v.__sym end
  if v.__h ~= nil then
    if v.__h == false then return nil end
    if e.t == "Handle<PropertySet>" then return handleOf(getSet(v.__h)) end
    return { __h = v.__h }
  end
  if v.__color then return { r = v.r, g = v.g, b = v.b, a = v.a } end
  return v
end
local function typeDefault(t)
  t = t:lower()
  if t == "bool" then return false end
  if t == "int" or t == "int32" or t == "float" or t == "uint32" then return 0 end
  if t == "string" or t == "symbol" then return "" end
  if t == "propertyset" then return newSet("<embedded>") end
  if t == "arraystring" or t:find("^dcarray") then return { __c = "DCArray<String>", items = {} } end
  return { __t = t }
end
local typeAlias = { kbool = "bool", int = "int32", float = "float", string = "String", bool = "bool" }
local function convert(e, value)
  local t = e.t:lower()
  if t == "bool" then if type(value) == "boolean" then return value end return nil end
  if t == "int32" or t == "int" or t == "uint32" then if type(value) == "number" then return value >= 0 and math.floor(value) or -math.floor(-value) end; if type(value) == "string" then return tonumber(value) or 0 end return nil end
  if t == "float" then if type(value) == "number" then return value end; if type(value) == "string" then return tonumber(value) or 0 end return nil end
  if t == "string" then if type(value) == "string" then return value end; if type(value) == "number" then return string.format("%.14g", value) end return nil end
  if t == "vector3" then if type(value) == "table" then return { __vec = true, x = value.x or 0, y = value.y or 0, z = value.z or 0 } end return nil end
  if type(value) == "table" and rawget(value, "__set") then return rawget(value, "__set") end
  return value
end
local CALLBACKS = {}
local function propSet(s, key, value)
  if not s or value == nil then return end
  local e, owner = findKey(s, key)
  if not e then return end
  local v = convert(e, value)
  if v == nil then return end
  local own = s.keys[key]
  if not own then own = { n = e.n, t = e.t, v = e.v }; s.keys[key] = own; s.order[#s.order + 1] = key end
  if own.v ~= v then
    own.v = v
    W("    [write] ", s.name, " [", e.n, "] = ", fmtv(type(v) == "table" and "<" .. (v.name or v.__c or "table") .. ">" or v))
  end
end
PS_MT.__index = function(h, k)
  local s = rawget(h, "__set")
  local e = findKey(s, keyName(k))
  if not e then return nil end
  return toLua(e)
end
PS_MT.__newindex = function(h, k, v) propSet(rawget(h, "__set"), keyName(k), v) end
CONTAINER_MT.__index = {
  iterator = function(self)
    local c, i = self.__container, 0
    return function()
      i = i + 1
      if i > #c.items then return nil end
      local k = c.keys and c.keys[i] or (i - 1)
      local v = c.items[i]
      if type(v) == "table" and v.__ps then v = handleOf(defFromData("<embedded>", v.__ps)) end
      return k, v
    end
  end,
  size = function(self) return #self.__container.items end,
  insert = function(self, v) local c = self.__container; c.items[#c.items + 1] = v end,
}

---------------------------------------------------------------- engine API
local E = {}
local calls = {}
local function rec(name, ...) W(name, "(", fmt(...), ")") end
local engineNames = {}
for line in io.lines(REG) do engineNames[line:match("^([^\t]+)")] = true end

local function ret(name, f) E[name] = function(...) local r = { f(...) }; W(name, "(", fmt(...), ") -> ", fmt(table.unpack(r, 1, select("#", table.unpack(r)) > 0 and #r or 0))); return table.unpack(r) end end
local function retn(name, n, f) E[name] = function(...) local r = table.pack(f(...)); W(name, "(", fmt(...), ") -> ", fmt(table.unpack(r, 1, r.n))); return table.unpack(r, 1, r.n) end end
local function noop(name) E[name] = function(...) rec(name, ...) end end

-- platform (PC retail GOG)
for _, n in ipairs({ "IsToolBuild", "IsToolBuildRaw", "IsRunningFromMaya", "IsEngineMac", "IsEngineAndroid", "IsEngineAndroidTV", "IsEngineIPhone",
  "IsEnginePS3", "IsEnginePS4", "IsEngineVita", "IsEngineWii", "IsEngineWiiU", "IsEngineXbox360", "IsEngineXBOne", "InputSupportsTouch", "InputHasTouch",
  "IsRunningSteam", "IsRunningFromCommandLine" }) do retn(n, 1, function() return false end) end
retn("IsEnginePC", 1, function() return true end)
retn("IsRunningGog", 1, function() return true end)
retn("PlatformGetDeviceModel", 1, function() return "" end)
retn("GetUserSystemLanguage", 1, function() return "english" end)
local CURLANG = "english"
retn("LangSetCurLanguage", 0, function(l) CURLANG = l end)
retn("LangGetCurLanguage", 1, function() return CURLANG end)
retn("PlatformIsUserSignedIn", 1, function() return true end)
retn("PlatformIsConnectedToInternet", 1, function() return false end)

-- properties
retn("GetPreferences", 1, function() return handleOf(PREFS) end)
retn("PropertyGet", 1, function(s, k) s = toSet(s); local e = findKey(s, keyName(k)); if e then return toLua(e) end return nil end)
retn("PropertySet", 0, function(s, k, v) propSet(toSet(s), keyName(k), v) end)
retn("PropertyExists", 1, function(s, k, sp) s = toSet(s); if not s then return false end; if sp == false then return s.keys[keyName(k)] ~= nil end return findKey(s, keyName(k)) ~= nil end)
retn("PropertyCreate", 0, function(s, k, t, v)
  s = toSet(s); if not s then return end
  local key = keyName(k)
  if s.keys[key] then return end
  local tn = typeAlias[tostring(t):lower()] or tostring(t)
  local e = { n = tostring(k), t = tn, v = typeDefault(tn) }
  s.keys[key] = e; s.order[#s.order + 1] = key
  W("    [create] ", s.name, " [", tostring(k), "] : ", tn)
  if v ~= nil then propSet(s, key, v) end
end)
retn("PropertyRemove", 0, function(s, k) s = toSet(s); if s and s.keys[keyName(k)] then s.keys[keyName(k)] = nil; W("    [remove] ", s.name, " [", tostring(k), "]") end end)
retn("PropertyAddGlobal", 0, function(s, p) s = toSet(s); if not s then return end; local pn = propName(type(p) == "table" and (rawget(p, "__setname") or "") or tostring(p)); for _, x in ipairs(s.parents) do if x:lower() == pn:lower() then return end end; s.parents[#s.parents + 1] = pn; W("    [parent] ", s.name, " += ", pn) end)
retn("PropertyHasGlobal", 1, function(s, p)
  s = toSet(s); if not s then return false end
  local pn = propName(type(p) == "table" and (rawget(p, "__setname") or "") or tostring(p)):lower()
  local function has(x, d) if not x or d > 20 then return false end; for _, q in ipairs(x.parents) do if q:lower() == pn or has(getSet(q), d + 1) then return true end end return false end
  return has(s, 0)
end)
retn("PropertyIsLocal", 1, function(s, k) s = toSet(s); return s ~= nil and s.keys[keyName(k)] ~= nil end)
retn("PropertyMakeLocal", 0, function(s, k) s = toSet(s); local e = findKey(s, keyName(k)); if s and e and not s.keys[keyName(k)] then s.keys[keyName(k)] = { n = e.n, t = e.t, v = e.v } end end)
retn("PropertyAddKeyCallback", 0, function(s, k, f) end)
retn("PropertyAddMultiKeyCallback", 0, function() end)
retn("PropertyGetKeys", 1, function(s) s = toSet(s); local t = {}; if s then for _, k in ipairs(s.order) do if s.keys[k] then t[#t + 1] = s.keys[k].n end end end; return t end)
retn("PropertyGetKeyPropertySet", 1, function(s, k) local _, owner = findKey(toSet(s), keyName(k)); return handleOf(owner) end)
retn("ContainerGetNumElements", 1, function(c) if type(c) == "table" and rawget(c, "__container") then return #c.__container.items end return 0 end)
retn("ContainerGetElement", 1, function(c, i)
  if type(c) ~= "table" or not rawget(c, "__container") then return nil end
  local cc = c.__container
  if type(i) == "string" and cc.keys then for j, k in ipairs(cc.keys) do if k == i then return cc.items[j] end end return nil end
  return cc.items[math.floor(tonumber(i) or 0) + 1]
end)
retn("ContainerInsertElement", 0, function(c, v, k) if type(c) == "table" and rawget(c, "__container") then local cc = c.__container; cc.items[#cc.items + 1] = v; if k and cc.keys then cc.keys[#cc.keys + 1] = k end end end)

-- resources and sets
retn("ResourceExists", 1, function(x) if type(x) == "table" then return rawget(x, "__ScriptObject") ~= nil end; if type(x) ~= "string" then return false end return fileVisible(x) end)
retn("Create", 1, function(p) local n = tostring(p):lower():gsub("^.*[/>\\]", ""); if CREATED[n] or fileVisible(n) then return false end; CREATED[n] = true; if n:find("%.prop$") then PS[n] = newSet(n) end; return true end)
retn("Load", 1, function(x) if type(x) == "table" then return x end; local s = getSet(x); if s then return handleOf(s) end; if fileVisible(tostring(x)) then return { __h = tostring(x) } end return nil end)
retn("FileSetExtension", 1, function(s, ext) s = tostring(s); ext = tostring(ext):gsub("^%.", ""); local b = s:match("^(.*)%.[^.]*$") or s; return b .. "." .. ext end)
retn("FileStripExtension", 1, function(s) s = tostring(s); return s:match("^(.*)%.[^.]*$") or s end)
local function SET(n) return SETS[tostring(n):lower()] end
retn("ResourceSetExists", 1, function(n) return SET(n) ~= nil end)
retn("ResourceSetEnabled", 1, function(n) local s = SET(n); if not s then return false end return s.enabled end)
retn("ResourceSetIsSticky", 1, function(n) local s = SET(n); if not s then return nil end return s.sticky end)
retn("ResourceSetIsBootable", 1, function(n) local s = SET(n); if not s then return nil end return s.bootable end)
retn("ResourceSetIsDynamic", 1, function(n) local s = SET(n); if not s then return nil end return s.dynamic end)
retn("ResourceSetEnable", 0, function(n, p) local s = SET(n); if s and not s.enabled then if p then s.prio = p end; s.enabled = true; W("    [set] enable ", s.name) end end)
retn("ResourceSetDisable", 1, function(n, b) local s = SET(n); if not s then return nil end; if not s.enabled and not b then return false end; s.enabled = false; W("    [set] disable ", s.name); return true end)
retn("ResourceSetResourceExists", 1, function(set, f)
  local sets = FILES[tostring(f):lower()]; if not sets then return false end
  for _, x in ipairs(sets) do if x:lower() == tostring(set):lower() then return true end end
  -- patch sets mapped into the set's logical location
  local st = SET(set); if not st then return false end
  for _, x in ipairs(sets) do local o = SET(x); if o and o.dest == st.logical then return true end end
  return false end)
retn("ResourceSetDefaultLocation", 0, function() end)
retn("ResourceAchiveFind", 1, function() return { "MCSM_pc_Boot_data.ttarch2", "MCSM_pc_Menu_data.ttarch2", "MCSM_pc_Minecraft101_data.ttarch2" } end)
retn("ResourceArchiveIsActive", 1, function(a) return true end)
retn("ResourceLocationGetNames", 1, function(loc, mask)
  local pat = "^" .. tostring(mask):lower():gsub("[%.%-%+%[%]%(%)%^%$]", "%%%0"):gsub("%*", ".*") .. "$"
  local out = {}
  for n, sets in pairs(FILES) do
    if n:find(pat) then
      for _, x in ipairs(sets) do local st = SET(x); if st and st.enabled and (st.logical == loc or st.dest == loc) then out[#out + 1] = n; break end end
    end
  end
  table.sort(out)
  return out end)
retn("ResourceLocationGetSymbols", 1, function(loc, mask) return {} end)

-- threads (load-time: run to first yield)
local THREADS = {}
local function inThread() local co, main = coroutine.running(); return not main end
retn("ThreadStart", 1, function(f, ...)
  if type(f) ~= "function" then return end
  local co = coroutine.create(f)
  local h = { __thread = co }
  THREADS[#THREADS + 1] = h
  W("    [thread start]")
  local ok, err = coroutine.resume(co, ...)
  if not ok then W("    [thread error] ", tostring(err)) end
  return h
end)
for _, n in ipairs({ "Yield", "WaitForNextFrame", "WaitForCallbacks", "Sleep" }) do
  E[n] = function(...) rec(n, ...); if inThread() then coroutine.yield() end end
end
retn("GetCurrentThread", 1, function() return nil end)
retn("ThreadIsRunning", 1, function(h) return h ~= nil and type(h) == "table" and h.__thread ~= nil and coroutine.status(h.__thread) ~= "dead" end)

-- scenes, agents (nothing is active during a load)
retn("AgentFind", 1, function() return nil end)
retn("AgentExists", 1, function() return false end)
retn("SceneIsActive", 1, function() return false end)
retn("SceneGetActiveSceneNames", 1, function() return {} end)
retn("RenderGetQualityLevels", 1, function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9 } end)
retn("Vector", 1, function(x, y, z) return { __vec = true, x = x or 0, y = y or 0, z = z or 0 } end)
retn("Color", 1, function(r, g, b, a) return { r = r or 0, g = g or 0, b = b or 0, a = a or 0 } end)
retn("GetFrameTime", 1, function() return 0 end)
retn("GetTotalTime", 1, function() return 0 end)
retn("SymbolToString", 1, function() return "" end)
retn("DoString", 0, function() end)
retn("FileGetHomeDirectory", 1, function() return "" end)
retn("FileExists", 1, function() return false end)
retn("StringToSymbol", 1, function(s) return s end)
retn("Revert", 0, function() end)
-- user save store: saveslot1.bundle with metadata_slot.prop {Player Choice = 4 (male)}
local SLOT = newSet("metadata_slot.prop", { "metadata_slot.prop" })
SLOT.keys["player choice"] = { n = "Player Choice", t = "float", v = 4 }
SLOT.order[1] = "player choice"
CREATED["saveslot1.bundle"] = true
retn("BundleGetResource", 1, function(b, n) if tostring(n):lower() == "metadata_slot.prop" then return handleOf(SLOT) end return nil end)

---------------------------------------------------------------- Lua state per phase
local SCRIPTS = {}
for name in io.popen('ls "' .. SIM .. '/scripts"'):lines() do
  SCRIPTS[(name:gsub("%.luac$", ".lua")):lower()] = SIM .. "/scripts/" .. name
end
local PENDING_LOADSCRIPT
local function newState(phase)
  local G = {}
  for k, v in pairs(_G) do G[k] = v end
  G._G = G
  G.arg = nil
  G.string = {}; for k, v in pairs(string) do G.string[k] = v end
  G.math = {}; for k, v in pairs(math) do G.math[k] = v end
  G.table = {}; for k, v in pairs(table) do G.table[k] = v end
  G.string.gfind = string.gmatch; G.math.mod = math.fmod; G.unpack = table.unpack; G.loadstring = load
  G.table.getn = function(t) return rawlen(t) end
  G.table.find = function(t, v) for k, x in pairs(t) do if x == v then return k end end return nil end
  G.table.contains = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
  G.error = function(...) W("error(", fmt(...), ")") end
  G.print = function(...) end
  G.os = { date = os.date, time = os.time, clock = os.clock }
  G.io = nil
  local loaded = {}
  local function loadModule(name)
    local p = SCRIPTS[tostring(name):lower()]
    if not p then return nil, "Couldn't read file: " .. tostring(name) end
    local f, err = loadfile(p, "b", G)
    return f, err
  end
  G.require = function(name)
    local key = tostring(name):lower()
    if loaded[key] ~= nil then return loaded[key] end
    local f, err = loadModule(name)
    if not f then W("  [require missing] ", tostring(name)); error(err, 0) end
    W("  [require] ", tostring(name))
    loaded[key] = true
    local r = f(name)
    if r ~= nil then loaded[key] = r end
    return loaded[key]
  end
  G.dofile = function(name)
    local f, err = loadModule(name)
    if not f then W("  [dofile missing] ", tostring(name)); error(err, 0) end
    W("  [dofile] ", tostring(name))
    return f()
  end
  G.loadfile = function(name, env) return loadModule(name) end
  E.LoadScript = function(name) W("LoadScript(", fmt(name), ")  -- pending"); PENDING_LOADSCRIPT = name end
  E.ResetGame = function(name, sets) W("ResetGame(", fmt(name, sets), ")") end
  setmetatable(G, { __index = function(t, k)
    local f = E[k]
    if f then return f end
    if engineNames[k] then
      local s = function(...) W(k, "(", fmt(...), ")  [stub nil]") end
      rawset(t, k, s); return s
    end
    return nil
  end })
  G.loaded = false
  G.sceneOpenedFromTool = false
  return G, loadModule
end
local function runFile(G, loadModule, name, how)
  local f, err = loadModule(name)
  if not f then W("!! cannot load ", name, ": ", tostring(err)); return end
  W("== ", how or "run", " ", name)
  local ok, e = pcall(f)
  if not ok then W("!! error in ", name, ": ", tostring(e)) end
end
local function scriptManagerInit(phase, runSystem, runEngine)
  W("")
  W("################ ScriptManager_Init (", phase, ")")
  local G, lm = newState(phase)
  if runEngine then runFile(G, lm, "_engine.lua", "Engine Script") end
  if runSystem then
    G._ttbCollectGlobals = true
    runFile(G, lm, "_system.lua", "ttDoSystemFile")
  end
  return G, lm
end

local PHASES = arg[4] or "all"
-- Phase A: GameEngine::Initialize -> ScriptManager_Init(0,1) -> _engine.lua; RunScriptFile("_project.lua")
if PHASES == "all" or PHASES:find("A") then
  local G, lm = scriptManagerInit("engine init", false, true)
  runFile(G, lm, "_project.lua", "RunScriptFile")
end
-- Phase B: first frame: pending "_boot.lua" -> full reset, _engine, _system, _boot.lua
if PHASES == "all" or PHASES:find("B") then
  local G, lm = scriptManagerInit("_boot.lua", true, true)
  runFile(G, lm, "_boot.lua", "RunScriptFile")
end
-- Phase C: ResetGame("TheEnd.lua", {Minecraft101, UI, Menu}) for a male-Jesse new game
if PHASES == "all" or PHASES:find("C") then
  -- state as after SubProject_Switch("Minecraft101") + PlayerChoice male
  for _, s in pairs(SETS) do if s.bootable then s.enabled = false end end
  for _, n in ipairs({ "Minecraft101", "UI", "Menu", "JesseMale", "JesseMale101", "JesseMaleChores101" }) do SETS[n:lower()].enabled = true end
  propSet(PREFS, "current subproject", "Minecraft101")
  propSet(PREFS, "saved game bundle", "saveslot1.bundle")
  local G, lm = scriptManagerInit("ResetGame -> TheEnd.lua", true, true)
  runFile(G, lm, "TheEnd.lua", "RunScriptFile")
end
if PHASES == "all" or PHASES:find("D") then
  local G, lm = scriptManagerInit("LoadScript -> ForestTreehouse.lua", true, true)
  runFile(G, lm, "ForestTreehouse.lua", "RunScriptFile")
end
trace:close()
