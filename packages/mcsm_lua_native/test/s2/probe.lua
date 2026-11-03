-- The S2 Lua profile probe: number text, number parsing, arithmetic, the
-- math library, the integer conversions, math.random and os.date, as one
-- table of lines per section. It runs unchanged in Minecraft2.exe (through
-- the S2 harness's `lua` command) and in mcsm_lua with the minecraft2
-- profile; the two outputs must be equal line for line
-- (docs/formats/s2/lua.md).
local P = {}
local huge = 1 / 0
local nan = 0 / 0
local ldexp, frexp = math.ldexp, math.frexp

-- A number's exact float bits as text: mantissa (24 bits) and exponent.
local function B(x)
  if x ~= x then return "NaN" .. tostring(x) end
  if x == huge then return "+inf" end
  if x == -huge then return "-inf" end
  if x == 0 then return 1 / x > 0 and "+0" or "-0" end
  local m, e = frexp(x)
  return tostring(m * 16777216) .. "p" .. tostring(e)
end

local function esc(s)
  return (s:gsub("[%c\128-\255\\]", function(c) return "\\" .. c:byte() end))
end

local function V(v)
  local t = type(v)
  if t == "number" then return B(v) end
  if t == "string" then return "'" .. esc(v) .. "'" end
  return tostring(v)
end

-- pcall(f, ...) as text: the values, or the error message.
local function R(f, ...)
  local r = { pcall(f, ...) }
  local n = 0
  for k in pairs(r) do if k > n then n = k end end
  local parts = {}
  for i = 2, n do parts[#parts + 1] = V(r[i]) end
  -- The exe finds a function's name by walking the globals in hash order,
  -- which its random string seed changes per launch: "_G.select" or
  -- "select"; the prefix is dropped.
  local text = table.concat(parts, " "):gsub("'_G%.", "'")
  return (r[1] and "ok " or "err ") .. text
end

-- An exact generator: an additive lagged Fibonacci (55, 24) modulo 2^23,
-- so every sum stays below 2^24 and is exact in float32.
local lag, li = {}, 0
local function nexts()
  li = li % 55 + 1
  lag[li] = (lag[li] + lag[(li + 30) % 55 + 1]) % 8388608
  return lag[li]
end
local function reseed(s)
  local q = s % 4096
  for i = 1, 55 do
    q = (q * 1029 + 1) % 4096
    lag[i] = (q * 2048 + i * 37) % 8388608
  end
  li = 0
  for _ = 1, 300 do nexts() end
end
local function rnd(n) return nexts() % n end
local function rx(lo, hi)
  local x = ldexp(8388608 + nexts(), -24 + lo + rnd(hi - lo + 1))
  if rnd(2) == 1 then x = -x end
  return x
end

local negzero = 0 * -1
local specials = {
  0, negzero, 1, -1, 0.5, -0.5, 1.5, 2.5, -2.5, 0.125, 0.375, 0.05, 0.1, 1 / 3,
  2 / 3, 100, 1e-5, 1e-4, 123.456, 999.9995, 1e10, 1e14, 1e15, 1e16, 1e20,
  123456.789, ldexp(16777215, 104), ldexp(1, -126), ldexp(1, -149),
  ldexp(12345, -149), ldexp(1, 24), ldexp(1, 31), ldexp(1, 32), ldexp(1, 53),
  ldexp(1, 63), ldexp(1, 64), ldexp(1, 100), ldexp(12345, -15),
  ldexp(3, -4), ldexp(5, -11), ldexp(1, -20), 2147483520, -2147483648,
  4294967040, 3.7, -3.7, huge, -huge, nan, -nan,
}

-- Floats whose exact expansion rounds differently at 15 or 17 digits.
local ties = {
  ldexp(7, -3), ldexp(25, -5), ldexp(12345, -15), ldexp(1001, -10),
  ldexp(8388609, -23), ldexp(16777213, -25), ldexp(9999999, -27),
  ldexp(13421773, -27), ldexp(11184811, -25), ldexp(10066330, -30),
}

function P.tostr()
  local o = {}
  for i, v in ipairs(specials) do o[#o + 1] = i .. " " .. tostring(v) end
  for i, v in ipairs(ties) do o[#o + 1] = "t" .. i .. " " .. tostring(v) end
  reseed(7)
  for i = 1, 400 do
    local v = rx(-70, 70)
    o[#o + 1] = "r" .. i .. " " .. B(v) .. " " .. tostring(v) .. " " .. (v .. "")
  end
  return table.concat(o, "\n")
end

local ffmt = {
  "%e", "%.0e", "%#.0e", "%.3e", "%E", "%10.3e", "%-12.2e|", "%f", "%.0f",
  "%#.0f", "%.1f", "%.2f", "%.3f", "%10.3f", "%-10.3f|", "%010.3f",
  "%+.3f", "% .3f", "%.20f", "%.60f", "%g", "%.0g", "%.1g", "%.3g", "%#g",
  "%#.3g", "%G", "%.14g", "%.17g", "%.20g", "%a", "%A", "%.0a", "%.1a",
  "%.3a", "%12.2a", "%-12.1A|", "%5s", "%s", "%5.2s", "%08.3f", "%+010.2e",
  "%#.0g", "%#.3f", "%#.0a", "%#.0E", "%012.2a", "%+.1a", "%-+8.0f|",
}
local ifmt = {
  "%d", "%5d", "%-5d|", "%05d", "%+d", "% d", "%i", "%.3d", "%.0d", "%x",
  "%X", "%#x", "%#o", "%o", "%u", "%8.3x", "%c",
}
local ivals = {
  0, 1, -1, 3.7, -3.7, 0.5, -0.5, 255, 65, 2147483520, -2147483648,
  ldexp(1, 31), 4294967040, ldexp(1, 32), ldexp(1, 40), -ldexp(1, 40), huge,
  -huge, nan, ldexp(1, 32) + 66,
}

function P.fmt()
  local o = {}
  for _, f in ipairs(ffmt) do
    for i, v in ipairs(specials) do
      o[#o + 1] = f .. " " .. i .. " " .. R(string.format, f, v)
    end
    for i, v in ipairs(ties) do
      o[#o + 1] = f .. " t" .. i .. " " .. R(string.format, f, v)
    end
  end
  for _, f in ipairs(ifmt) do
    for i, v in ipairs(ivals) do
      o[#o + 1] = f .. " " .. i .. " " .. R(string.format, f, v)
    end
  end
  local misc = {
    { "%q", "a\0b\1c\r\n\"\\\200z" }, { "%q", 15 }, { "%q", 1 / 3 },
    { "%5.1s|", "abc" }, { "%-5s|", "ab" }, { "%s", true }, { "%d", "12" },
    { "%d", "0x10" }, { "%f", "1e2" }, { "%5%" }, { "%y", 1 }, { "%123d", 1 },
    { "%-+ #0d", 1 }, { "%-+ #00d", 1 }, { "%s", ("x"):rep(120) },
    { "%.3s", ("y"):rep(120) }, { "%c%c%c", 76, 117, 97 }, { "%d" },
  }
  for i, m in ipairs(misc) do
    o[#o + 1] = "m" .. i .. " " .. R(string.format, unpack(m))
  end
  return table.concat(o, "\n")
end

local nums = {
  "0", "1", "-1", "  12  ", "\t5\n", "0x10", "0X1f", "0x1p4", "0x.8",
  "0x1.8p1", "0x1P-2", "0x", "0xg", "1e", "1e5", "1E+5", "1e-50", "1e39",
  "-1e39", "3.4028235e38", "3.4028236e38", "3.40282357e38", "1.4e-45",
  "7e-46", "7.1e-46", "1e-45", "0.1", "0.10000000000000000555", "2.5", ".5",
  "5.", ".", "-.5", "+5", "- 5", "inf", "nan", "1e400", "1e-400",
  "4.9406564584124654e-324", "123456789012345678901234567890", "0.000001",
  "1,5", "", " ", "5 x", "0x7fffffff", "0xffffffffff", "16777217",
  "16777217.000000001", "16777219", "1.17549421e-38", "1.1754942e-38",
  "33554435", "9007199254740993", "0.30000001192092896",
  "1.00000005960464477539", "1.0000000596046447753906250001",
}
local based = {
  { "ff", 16 }, { "FF", 16 }, { "zz", 36 }, { "ZZ", 36 }, { "777", 8 },
  { ("1"):rep(32), 2 }, { ("1"):rep(40), 2 }, { "123456789", 10 },
  { "167772157", 10 }, { "167772151", 10 }, { "999999999999", 10 },
  { "ffffffff", 16 }, { "fffffffff", 16 }, { "7fffffff", 16 },
  { "8", 8 }, { " 10 ", 16 }, { "-ff", 16 }, { "+ff", 16 }, { "", 16 },
  { "10", 1 }, { "10", 37 }, { "10", ldexp(1, 32) + 16 }, { 10, 16 },
  { "1.5", 10 }, { "zzzzzzzzzz", 36 }, { "123456789abcdef", 16 },
  { "1e5", 16 }, { "-", 10 }, { "\2251", 36 },
}

function P.tonum()
  local o = {}
  for i, s in ipairs(nums) do
    o[#o + 1] = i .. " " .. R(tonumber, s)
    o[#o + 1] = i .. "+ " .. R(function() return s + 0 end)
  end
  for i, a in ipairs(based) do
    o[#o + 1] = "b" .. i .. " " .. R(tonumber, a[1], a[2])
  end
  return table.concat(o, "\n")
end

local pairsA = {
  { 1, 0.1 }, { -1, 0.1 }, { 5.5, 2 }, { -5.5, 2 }, { 5.5, -2 }, { 5, 3 },
  { -5, 3 }, { 5, -3 }, { 1, 0 }, { 0, 0 }, { huge, 1 }, { 1, huge },
  { -1, huge }, { 1e30, 3 }, { 0.3, 0.1 }, { 7, 0.7 }, { 1e-30, 1e-31 },
  { 16777218, 3 }, { -0.5, 1 }, { negzero, 1 }, { 2, 0.5 }, { 2, -1 },
  { 10, -5 }, { -8, 1 / 3 }, { 0, -1 }, { -2, 3 }, { -2, 0.5 }, { huge, 0 },
  { 1, nan }, { 2, 128 }, { 2, -149 }, { 2, -150 }, { 1.0000001, 1e7 },
  { 0.5, 2 }, { nan, 0 }, { 10, 0.5 }, { 3, 0.1 },
}

function P.arith()
  local o = {}
  for i, p in ipairs(pairsA) do
    local a, b = p[1], p[2]
    o[#o + 1] = i .. " " .. B(a % b) .. " " .. B(a ^ b) .. " " .. B(a / b)
      .. " " .. B(math.fmod(a, b)) .. " " .. B(math.pow(a, b))
  end
  reseed(11)
  for i = 1, 300 do
    local a, b = rx(-20, 20), rx(-20, 20)
    o[#o + 1] = "m" .. i .. " " .. B(a) .. " " .. B(b) .. " " .. B(a % b)
      .. " " .. B(math.fmod(a, b))
  end
  local c = 0
  for _ = 1, 2, 0.1 do c = c + 1 end
  o[#o + 1] = "for " .. c
  o[#o + 1] = "nan " .. tostring(-nan + 1) .. " " .. tostring(1 + -nan) .. " "
    .. tostring(-nan * 0) .. " " .. tostring(nan - -nan) .. " "
    .. tostring(-nan - nan) .. " " .. tostring(-nan / 2) .. " "
    .. tostring(-nan % 2) .. " " .. tostring(2 % -nan) .. " "
    .. tostring(-nan ^ 2) .. " " .. tostring((-nan) ^ 0) .. " "
    .. tostring(-(-nan)) .. " " .. tostring(math.abs(nan)) .. " "
    .. tostring(math.floor(-nan)) .. " " .. tostring(math.max(-nan, 1))
  o[#o + 1] = "cat " .. (10 .. 20) .. " " .. (1.5 .. "") .. " "
    .. (negzero .. "") .. " " .. (1e38 * 10 .. "") .. " " .. (-nan .. "")
  o[#o + 1] = "coerce " .. R(function() return "10" + 1, "0x10" * 2,
    " 5 " * 2, "1e2" / 1 end) .. " " .. R(function() return "5x" + 0 end)
  return table.concat(o, "\n")
end

local mvals = {
  0, negzero, 1, -1, 0.5, -0.5, 2, 3.7, -3.7, math.pi, math.pi / 2, 10, 100,
  1e10, 1e30, -1e30, huge, -huge, nan, ldexp(1, -140), 1e-7, 0.9999999,
}

function P.math()
  local o = {}
  local f1 = {
    "abs", "floor", "ceil", "sqrt", "exp", "log", "sin", "cos", "tan",
    "asin", "acos", "atan", "sinh", "cosh", "tanh", "deg", "rad",
  }
  for _, n in ipairs(f1) do
    for i, v in ipairs(mvals) do
      o[#o + 1] = n .. " " .. i .. " " .. R(math[n], v)
    end
  end
  for i, v in ipairs(mvals) do
    o[#o + 1] = "modf " .. i .. " " .. R(math.modf, v)
    o[#o + 1] = "frexp " .. i .. " " .. R(math.frexp, v)
    o[#o + 1] = "log10 " .. i .. " " .. R(math.log, v, 10)
    o[#o + 1] = "log2 " .. i .. " " .. R(math.log, v, 2)
    o[#o + 1] = "atan2 " .. i .. " " .. R(math.atan2, v, -1)
      .. " " .. R(math.atan2, 1, v) .. " " .. R(math.atan2, v, negzero)
  end
  local misc = {
    { "ldexp", 1, 200 }, { "ldexp", 1, -200 }, { "ldexp", 3, ldexp(1, 32) + 1 },
    { "ldexp", 1.5, -149 }, { "max", 1, nan, 3 }, { "max", nan, 1 },
    { "max", 0, negzero }, { "max", negzero, 0 }, { "min", 0, negzero },
    { "min", negzero, 0 }, { "min", 2, 1, nan }, { "fmod", 5, 0 },
    { "fmod", huge, 2 }, { "fmod", -6, 4 }, { "log", 8, 0 }, { "log", 0, 0 },
    { "pow", -1, huge }, { "pow", 1, nan }, { "atan2", 0, negzero },
    { "atan2", negzero, -1 }, { "atan2", huge, huge }, { "atan2", -huge, -huge },
    { "random", 1, 2, 3 }, { "max" }, { "floor", "2.5" },
  }
  for i, m in ipairs(misc) do
    o[#o + 1] = "x" .. i .. " " .. R(math[m[1]], unpack(m, 2))
  end
  o[#o + 1] = "pi " .. B(math.pi) .. " huge " .. B(math.huge)
  return table.concat(o, "\n")
end

-- One function over many generated inputs (the CRT's float maths): each
-- entry is the function, the input exponent range and whether it takes two
-- arguments (pow's base is positive and its exponent small).
local sweeps = {
  sin = { math.sin, -30, 8 }, cos = { math.cos, -30, 8 },
  tan = { math.tan, -30, 8 }, sinbig = { math.sin, 8, 40 },
  cosbig = { math.cos, 8, 40 }, tanbig = { math.tan, 8, 40 },
  asin = { math.asin, -30, 0 }, acos = { math.acos, -30, 0 },
  asin1 = { math.asin, -1, 0 }, acos1 = { math.acos, -1, 0 },
  atan = { math.atan, -30, 30 },
  sinh = { math.sinh, -30, 7 }, cosh = { math.cosh, -30, 7 },
  tanh = { math.tanh, -30, 5 }, exp = { math.exp, -30, 7 },
  log = { math.log, -126, 127 }, sqrt = { math.sqrt, -126, 127 },
  log10 = { function(x) return math.log(x, 10) end, -126, 127 },
  log2 = { function(x) return math.log(x, 2) end, -126, 127 },
  deg = { math.deg, -60, 60 }, rad = { math.rad, -60, 60 },
  pow = { math.pow, -8, 8, true }, atan2 = { math.atan2, -30, 30, true },
  powop = { function(a, b) return a ^ b end, -8, 8, true },
  fmod = { math.fmod, -30, 30, true },
  mod = { function(a, b) return a % b end, -30, 30, true },
  pownear = { math.pow, -30, -5, true }, powneg = { math.pow, -8, 8, true },
  expwide = { math.exp, -6, 7 }, logsub = { math.log, -150, -120 },
}

function P.sweep(name, n)
  local s = sweeps[name]
  local o = {}
  local h = 0
  for i = 1, #name do h = h * 31 + name:byte(i) end
  reseed(h)
  for _ = 1, n or 3000 do
    local a = rx(s[2], s[3])
    if s[4] then
      local b = rx(s[2], s[3])
      if name == "pownear" then
        a = 1 + a
        b = rx(-6, 6)
      elseif name == "powneg" then
        a = -math.abs(a)
        b = rnd(41) - 20 + (rnd(4) == 0 and 0.5 or 0)
      elseif name:sub(1, 3) == "pow" then
        a = math.abs(a)
        b = rx(-6, 3)
      end
      o[#o + 1] = B(a) .. " " .. B(b) .. " " .. B(s[1](a, b))
    else
      o[#o + 1] = B(a) .. " " .. B(s[1](a))
    end
  end
  return table.concat(o, "\n")
end

function P.int()
  local s = "abcdef"
  local big = ldexp(1, 32)
  local cases = {
    { s.sub, s, 2, 3e9 }, { s.sub, s, -3e9, 2 }, { s.sub, s, big + 2, big + 3 },
    { s.sub, s, 2.7, 4.2 }, { s.sub, s, -2.5 }, { s.byte, s, big + 1 },
    { s.byte, s, -1, 3e9 }, { string.char, 65 + 256 }, { string.char, big + 65 },
    { string.char, -1 }, { string.rep, "ab", 3, "," }, { string.rep, "x", big + 2 },
    { string.rep, "x", -1 }, { string.rep, "x", 2.9 }, { select, big + 1, "a", "b" },
    { select, -1, "a", "b" }, { s.find, s, "b", big + 1 }, { s.find, s, "b", -3e9 },
    { string.format, "%c", big + 66 }, { unpack, { 1, 2, 3 }, big + 1, big + 2 },
    { table.concat, { 1, 2, 3 }, ",", big + 2, big + 3 }, { bit32.lshift, 1, big + 3 },
    { bit32.band, -1 }, { bit32.band, big + 5 }, { bit32.band, 2.9 }, { bit32.band, -2.9 },
    { bit32.band, 3e38 }, { bit32.extract, 255, big + 2, 3 }, { s.gsub, s, "%w", "x", big + 2 },
    { string.rep, "ab", 0 }, { table.insert, {}, big + 1, "x" },
    { s.sub, s, nan }, { s.sub, s, huge }, { s.sub, s, -huge }, { string.char, nan },
  }
  local o = {}
  for i, c in ipairs(cases) do o[#o + 1] = i .. " " .. R(unpack(c)) end
  return table.concat(o, "\n")
end

function P.rand()
  local o = {}
  local function draws(tag)
    local d = {}
    for _ = 1, 4 do d[#d + 1] = B(math.random()) end
    for _ = 1, 4 do d[#d + 1] = V(math.random(100)) end
    for _ = 1, 4 do d[#d + 1] = V(math.random(-5, 5)) end
    for _ = 1, 3 do d[#d + 1] = R(math.random, 1, 3e9) end
    d[#d + 1] = R(math.random, ldexp(1, 40))
    d[#d + 1] = R(math.random, -ldexp(1, 40), ldexp(1, 40))
    d[#d + 1] = R(math.random, 0)
    d[#d + 1] = R(math.random, 3, 1)
    d[#d + 1] = R(math.random, 2.9)
    d[#d + 1] = R(math.random, nan)
    d[#d + 1] = R(math.random, huge)
    o[#o + 1] = tag .. " " .. table.concat(d, " ")
  end
  for _, sd in ipairs({ 1, 0, 65536, -1, 2.9, ldexp(1, 32), 12345, ldexp(1, 32) + 7 }) do
    math.randomseed(sd)
    draws("seed " .. V(sd))
  end
  o[#o + 1] = R(math.randomseed)
  return table.concat(o, "\n")
end

function P.misc()
  local o = {}
  local mt = { __eq = function() return true end }
  local t = setmetatable({}, mt)
  o[#o + 1] = "eq " .. tostring(t == "x") .. " " .. tostring("x" == t) .. " "
    .. tostring(t == 1) .. " " .. tostring(rawequal(t, "x")) .. " "
    .. tostring({} == "x")
  o[#o + 1] = "tfind " .. R(table.find, { 5, 6, 7 }, 6) .. " "
    .. R(table.contains, { 5, 6 }, 7) .. " " .. R(table.getn, { 1, 2, nil, 4 })
  local keys = { 3.5, -1, 100, ldexp(1, 40), 0.25, -7.75, 1e10, 2, 1, 0, -0.5 }
  local h = {}
  for _, k in ipairs(keys) do h[k] = true end
  local order = {}
  for k in pairs(h) do order[#order + 1] = tostring(k) end
  o[#o + 1] = "pairs " .. table.concat(order, " ")
  local strs = { "a" < "B", "a" < "b", "\233" < "z", "" < "a", "a\0b" < "a\0c",
    "Z" < "a", "abc" < "abd", "ab" < "abc" }
  for i, v in ipairs(strs) do o[#o + 1] = "cmp" .. i .. " " .. tostring(v) end
  o[#o + 1] = "case " .. esc(string.upper("aZ\224\233\255")) .. " "
    .. esc(string.lower("Az\192\201"))
  local tt = tostring({})
  o[#o + 1] = "tostr " .. #tt .. " " .. tostring(tt:match("^table: %x+$") ~= nil)
    .. " " .. tostring(tostring(print):match("^%a+: %x+$") ~= nil)
  o[#o + 1] = "err " .. R(error, "x") .. " " .. R(function() error("y") return 1 end)
  o[#o + 1] = "req " .. R(require, "NoSuchModuleS2Probe.lua")
  o[#o + 1] = "tb " .. V(debug.traceback("x"))
  o[#o + 1] = "patches " .. tostring(string.gfind == string.gmatch) .. " "
    .. tostring(math.mod == math.fmod) .. " " .. tostring(unpack == table.unpack)
    .. " " .. tostring(loadstring == load) .. " " .. tostring(#package.searchers)
  local dates = {
    { "!%Y-%m-%d %H:%M:%S", 0 }, { "!%c", 86400 * 365 + 3723 },
    { "!%x", 1e9 }, { "!%X", 1e9 }, { "!%p", 13 * 3600 }, { "!%p", 3600 },
    { "!%a %A %b %B %j %U %W %w %y %I %d %H %M %S %%", 1e9 },
    { "!%E", 0 }, { "!%F", 0 }, { "!%Z", 0 }, { "!%Ec", 0 },
    { "!%Y", -1 }, { "!%H", -43200 }, { "!%H", -43201 }, { "!%Y", -86400 * 400 }, { "!%Y", 4e9 }, { "!%Y", 3.5e10 },
    { "!%Y", ldexp(15886357, 11) }, { "!%Y", ldexp(15886358, 11) },
    { "!%Y", ldexp(15886361, 11) }, { "!%Y", ldexp(15886371, 11) },
    { "!%Y", ldexp(15886372, 11) }, { "!%Y", ldexp(15886373, 11) },
    { "!%Y", ldexp(15886374, 11) }, { "!%Y", ldexp(15886375, 11) },
    { "!%Y", huge }, { "!", 0 }, { "!%", 0 }, { "!%H", 59.9 },
  }
  for i, d in ipairs(dates) do o[#o + 1] = "date" .. i .. " " .. R(os.date, d[1], d[2]) end
  local tm = os.date("!*t", 1e9)
  o[#o + 1] = "tm " .. tm.year .. " " .. tm.month .. " " .. tm.day .. " " .. tm.hour
    .. " " .. tm.min .. " " .. tm.sec .. " " .. tm.wday .. " " .. tm.yday .. " "
    .. tostring(tm.isdst)
  o[#o + 1] = "difftime " .. R(os.difftime, 10, 3) .. " " .. R(os.difftime, 10)
  o[#o + 1] = "time " .. R(function()
    return os.time({ year = 2000, month = 1, day = 2, hour = 0 })
      - os.time({ year = 2000, month = 1, day = 1, hour = 0 })
  end)
  return table.concat(o, "\n")
end

return P
