local out = {}
local s = 12345
local function r()
  s = (s * 1029 + 1) % 4096
  return (s - 2048) / 256
end
local function B(x)
  if x ~= x then return "NaN" end
  if x == 0 then return 1 / x > 0 and "+0" or "-0" end
  local m, e = math.frexp(x)
  return tostring(m * 16777216) .. "p" .. tostring(e)
end
local fixed = {
  {1, 0, 0, 0, 0, 1}, {0, 0, 1, 1, 0, 0}, {1, 0, 0, -1, 0, 0}, {1, 0, 0, -1, 0.0001, 0},
  {0, 0, 0, 1, 0, 0}, {3, 4, 5, -2, 1, 7}, {1e-11, 0, 0, 0, 1e-11, 0}, {0, 1, 0, 0, 1, 0},
}
for i, v in ipairs(fixed) do
  local a, c = Vector(v[1], v[2], v[3]), Vector(v[4], v[5], v[6])
  out[#out + 1] = "f" .. i .. " " .. B(VectorGetYawDelta(a, c)) .. " " .. B(VectorGetRollDelta(a, c))
end
for i = 1, 300 do
  local a, c = Vector(r(), r(), r()), Vector(r(), r(), r())
  out[#out + 1] = i .. " " .. B(VectorGetYawDelta(a, c)) .. " " .. B(VectorGetRollDelta(a, c))
end
return table.concat(out, "\n")
