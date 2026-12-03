local t = {}
if t.a then
  print("a")
elseif t.b then
  print("b")
else
  print("c")
end
if t.x and t.y or t.z then
  t.w = 1
end
while t.n < 10 do
  t.n = t.n + 1
  if t.n == 5 then
    break
  end
end
repeat
  t.n = t.n - 1
until t.n <= 0 or t.stop
for i = 1, 10 do
  print(i)
end
for i = 10, 1, -2 do
  print(i)
end
for k, v in pairs(t) do
  if v then
    print(k)
  end
end
for _, v in ipairs(t) do
  for j = 1, v do
    if j > 3 then
      break
    end
    print(j)
  end
end
do
  local scoped = t.q
  print(scoped)
end
while true do
  if t.done then
    break
  end
  t.done = true
end
if not t.flag then
  return
end
print("end")
