local a, b = f(), g()
local lt = a < b
local le = a <= b
local gt = a > b
local eq = a == b
local ne = a ~= b
local both = a and b
local either = a or b
local pick = a and b or c
local notted = not a
local chain = a and b and c or d
if a < 1 and b > 2 or not c then
  print(lt, le, gt, eq, ne)
end
while a ~= nil and b do
  a = nil
end
local nest = (a or b) and (c or d)
print(both, either, pick, notted, chain, nest)
return a < b, a == "x"
