local count = 0
local function inc(n)
  count = count + (n or 1)
  return count
end
local obj = {}
function obj:method(a, b)
  return self, a + b
end
function obj.plain(...)
  local n = select("#", ...)
  local first, second = ...
  return n, first, second, ...
end
local function rec(n)
  if n <= 0 then
    return 0
  end
  return rec(n - 1)
end
obj.nested = function()
  return function()
    count = count + 1
    return inc(count)
  end
end
local x, y = obj:method(1, 2)
print(obj.plain(x, y), inc(), rec(3))
local results = {obj.plain(1, 2, 3)}
return results, ...
