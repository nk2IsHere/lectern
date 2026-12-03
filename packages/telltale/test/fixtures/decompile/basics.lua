local a, b, c = 1, 2.5, -3
local s = "tab\there \"quoted\" back\\slash bell\a nul\0 high\200"
local long = "first line\nsecond line\nthird ]] line"
local ends = "a\nb]"
local big, tiny, huge, edge = 1e10, 1e-5, 3.4e38, 2147483648
x = a + b * c - a / b % 3 ^ 2 ^ 0.5
y = (a + b) * (c - a) .. "s" .. s .. long
z = -a + not b == #s
w = - -a
v = (a .. b) .. c
glob = {}
glob.field = ends
glob["not a name"] = big + tiny + huge + edge
glob[1] = glob.field
local n = nil
local m
print(a, b, c, x, y, z, n, m)
