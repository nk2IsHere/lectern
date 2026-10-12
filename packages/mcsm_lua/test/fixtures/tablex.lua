-- The exe's table additions (run under the gameApp profile).
-- __eq is type-safe: the exe's patched equality calls it for mixed types too
-- (table.find compares every element with b).
local mt = {__eq = function(a, b) return type(a) == "table" and type(b) == "table" and a.id == b.id end}
local a, b = setmetatable({id = 1}, mt), setmetatable({id = 1}, mt)
local t = {10, 20, nil, 40, x = a}
return table.getn(t), table.find(t, 40), table.find(t, 99), table.find(t, b),
  table.contains(t, 20), table.contains(t, 21), math.mod(7, 3), unpack({5, 6})
