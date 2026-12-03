local list = {1, 2, 3, "four", 5.5}
local hash = {alpha = 1, beta = "two", ["gamma ray"] = 3, [10] = "ten"}
local mixed = {1, 2, key = "v", 3, nested = {inner = {deep = true}}}
local multi = {f(), g()}
local varg = {...}
local long = {
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
  21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40,
  41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55,
}
local keyed = {["goto"] = 1, ["end"] = 2, [true] = 3, [1.5] = 4}
local empty = {}
empty.a, empty.b = list[1], hash.alpha
print(list, hash, mixed, multi, varg, long, keyed, empty)
