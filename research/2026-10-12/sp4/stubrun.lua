-- Proof of concept for differential testing: run shipped MCSM bytecode in the reference
-- Lua 5.2.3-float VM with a logging stub of the engine API, and print a call trace.
-- Research only. usage:
--   lua52f stubrun.lua <lua dir (decrypted chunks)> <reg_table.tsv> <trace out> <root.lua>...
-- Engine functions (names from the exe's registration table) become stubs that log
-- their name and arguments and return nil; the exe's environment patches are applied
-- (GameApp.exe 0x51c13c). Script errors are caught per root and reported.
local dir, regPath, tracePath = arg[1], arg[2], arg[3]
local roots = {}
for i = 4, #arg do roots[#roots + 1] = arg[i] end

local files = {}
for name in io.popen('ls "' .. dir .. '"'):lines() do files[name:lower()] = dir .. "/" .. name end
local engine = {}
for line in io.lines(regPath) do engine[line:match("^([^\t]+)")] = true end

local trace = assert(io.open(tracePath, "w"))
local ncalls, distinct = 0, {}
local function fmt(v)
  local t = type(v)
  if t == "string" then return string.format("%q", #v > 60 and v:sub(1, 60) .. "…" or v) end
  if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
  return "<" .. t .. ">"
end
local function stub(name)
  return function(...)
    ncalls = ncalls + 1
    distinct[name] = (distinct[name] or 0) + 1
    local a = {}
    for i = 1, select("#", ...) do a[i] = fmt((select(i, ...))) end
    trace:write(name, "(", table.concat(a, ", "), ")\n")
    return nil
  end
end

-- the exe's environment patches
string.gfind = string.gmatch
math.mod = math.fmod
loadstring = load
error = function(...) trace:write("error(", fmt((...)), ")\n") end   -- engine error never raises
print = function(...) trace:write("print(", fmt((...)), ")\n") end
table.getn = function(t) return #t end
table.contains = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
table.find = function(t, v) for k, x in pairs(t) do if x == v then return k end end return nil end
local loaded = 0
local function loadModule(name)
  local p = files[name:lower()] or files[(name .. ".lua"):lower()]
  if not p then return nil, "no module " .. name end
  local f, err = loadfile(p, "b")
  if not f then return nil, err end
  loaded = loaded + 1
  return f
end
package.searchers = { function(name)
  local f, err = loadModule(name)
  return f or ("\n\t" .. err)
end }
dofile = function(name) local f = assert(loadModule(name)); return f() end
LoadScript = function(name) trace:write("LoadScript(", fmt(name), ")\n"); local f = assert(loadModule(name)); return f() end

-- unknown globals: engine names resolve to stubs, everything else stays nil
setmetatable(_G, { __index = function(t, k)
  if engine[k] then local s = stub(k); rawset(t, k, s); return s end
  return nil
end })

for _, r in ipairs(roots) do
  local f, err = loadModule(r)
  if not f then io.stderr:write("cannot load ", r, ": ", err, "\n")
  else
    local ok, e = pcall(f)
    io.stdout:write(r, ": ", ok and "ok" or ("error: " .. tostring(e)), "\n")
  end
end
trace:close()
local n = 0
for _ in pairs(distinct) do n = n + 1 end
print_ = io.stdout:write(("modules loaded %d, engine calls %d, distinct engine functions %d\n"):format(loaded, ncalls, n))
