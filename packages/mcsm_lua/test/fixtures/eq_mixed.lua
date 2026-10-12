-- Mixed-type equality (the exe's patched luaV_equalobj_, 0xa15590):
-- u is a userdata whose __eq compares case-insensitively with strings,
-- t a table whose __eq is true against 5.
local u, t = ...
local r = {}
r[#r + 1] = u == "key"
r[#r + 1] = "key" == u
r[#r + 1] = u == "other"
r[#r + 1] = u ~= "key"
r[#r + 1] = u == nil
r[#r + 1] = t == 5
r[#r + 1] = 1 == "1"
r[#r + 1] = rawequal(u, "key")
r[#r + 1] = table.contains ~= nil and table.contains({u}, "key")
return r
