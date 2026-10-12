-- Runs trace_harness in the reference oracle with file-backed host functions.
-- usage: lua52f trace_prelude_oracle.lua <chunkdir> <regtable.tsv> <out> <mode> <harness.luac> [roots...]
local dir, reg, outPath, mode, harness = arg[1], arg[2], arg[3], arg[4], arg[5]
local files = {}
for name in io.popen('ls "' .. dir .. '"'):lines() do
  if name:lower():match("%.lua$") then files[name:lower()] = name end
end
local names = {}
for line in io.lines(reg) do names[#names + 1] = line:match("^([^\t]+)") end
local outf = assert(io.open(outPath, "w"))
function host_out(s) outf:write(s, "\n") end
function host_read(name)
  local real = files[name:lower()] or files[(name .. ".lua"):lower()]
  if not real then return nil end
  local f = io.open(dir .. "/" .. real, "rb")
  local b = f:read("*a")
  f:close()
  return b
end
function host_engine() return names end
function host_list()
  local t = {}
  for _, v in pairs(files) do t[#t + 1] = v end
  table.sort(t)
  return t
end
HARNESS_MODE = mode
HARNESS_ROOTS = {}
for i = 6, #arg do HARNESS_ROOTS[#HARNESS_ROOTS + 1] = arg[i] end
dofile(harness)
outf:close()
