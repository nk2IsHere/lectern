-- Differential trace harness (mcsm_lua tests; ours, adapted from
-- research/2026-10-12/sp4/stubrun.lua). Runs shipped chunks with every engine
-- function stubbed (logs its name and arguments, returns nil) and the exe's
-- environment patches applied in Lua, in the reference oracle and in mcsm_lua
-- alike. I/O comes from host_out/host_read/host_engine/host_list globals;
-- HARNESS_MODE is "boot" (run HARNESS_ROOTS in one environment) or "each"
-- (every listed chunk's main function in its own environment).
local out, read = host_out, host_read
local engineNames = host_engine()
local engine = {}
for i = 1, #engineNames do engine[engineNames[i]] = true end

local function fmt(v)
  local t = type(v)
  if t == "string" then
    if #v > 60 then v = v:sub(1, 60) .. "..." end
    return string.format("%q", v)
  end
  if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
  return "<" .. t .. ">"
end

local function stub(name)
  return function(...)
    local a = {}
    for i = 1, select("#", ...) do a[i] = fmt((select(i, ...))) end
    out(name .. "(" .. table.concat(a, ", ") .. ")")
    return nil
  end
end

-- The exe's environment patches and overrides (docs/formats/lua-runtime.md).
string.gfind = string.gmatch
math.mod = math.fmod
unpack = table.unpack
loadstring = load
error = function(...) out("error(" .. fmt((...)) .. ")") end
print = function(...) out("print(" .. fmt((...)) .. ")") end
table.getn = function(t) return rawlen(t) end
table.contains = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
table.find = function(t, v) for k, x in pairs(t) do if x == v then return k end end return nil end

local loaded = 0
local function loadModule(name, env)
  local bytes = read(name)
  if not bytes then return nil, "no module " .. name end
  local f, err
  if env then f, err = load(bytes, "@" .. name, "b", env) else f, err = load(bytes, "@" .. name, "b") end
  if not f then return nil, err end
  loaded = loaded + 1
  return f
end
package.searchers = { function(name)
  local f, err = loadModule(name)
  if f then return f end
  return "\n\t" .. err
end }
dofile = function(name) local f = assert(loadModule(name)) return f() end
LoadScript = function(name)
  out("LoadScript(" .. fmt(name) .. ")")
  local f = assert(loadModule(name))
  return f()
end
setmetatable(_G, { __index = function(t, k)
  if engine[k] then local s = stub(k) rawset(t, k, s) return s end
  return nil
end })

local function run(name, env)
  local f, err = loadModule(name, env)
  if not f then out("cannot load " .. name .. ": " .. err) return end
  local ok, e = pcall(f)
  out(name .. ": " .. (ok and "ok" or ("error: " .. tostring(e))))
end

if HARNESS_MODE == "boot" then
  for _, r in ipairs(HARNESS_ROOTS) do run(r) end
else
  for _, name in ipairs(host_list()) do
    run(name, setmetatable({}, { __index = _G }))
  end
end
out(string.format("modules loaded %d", loaded))
