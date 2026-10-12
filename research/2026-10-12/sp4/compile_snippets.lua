-- Compile (never run) every snippet record with the reference Lua 5.2.3-float
-- compiler; write the dumps as '<kind> <ok> <nbytes>\n<dump>' for corpus_scan-style analysis.
-- usage: lua52f compile_snippets.lua <in.rec> <out.dumps>
local fin = assert(io.open(arg[1], "rb")); local fout = assert(io.open(arg[2], "wb"))
local n, fail = 0, {}
while true do
  local hdr = fin:read("*l"); if not hdr then break end
  local kind, len = hdr:match("^(%S+) (%d+)$")
  local text = fin:read(tonumber(len))
  n = n + 1
  local fn, err = load(text, "=snippet", "t")
  if fn then local d = string.dump(fn); fout:write(kind, " 1 ", #d, "\n", d)
  else fail[#fail + 1] = kind .. ": " .. err .. " | " .. text:sub(1, 80) end
end
fout:close()
print(("compiled %d snippets, %d failed"):format(n - #fail, #fail))
for _, f in ipairs(fail) do print("FAIL " .. f) end
