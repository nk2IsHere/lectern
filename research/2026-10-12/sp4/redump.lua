-- Research oracle check (run with a reference Lua 5.2.3 built with float lua_Number
-- and the 32-bit size_t chunk format): load each chunk named on stdin, dump it back
-- with string.dump and compare with the original bytes. Never runs the chunks.
local ok, same, bad = 0, 0, 0
for path in io.lines() do
  local f = assert(io.open(path, "rb")); local orig = f:read("*a"); f:close()
  local fn, err = load(orig, "=x", "b")
  if not fn then bad = bad + 1; io.stderr:write("LOADFAIL ", path, " ", err, "\n")
  else
    ok = ok + 1
    if string.dump(fn) == orig then same = same + 1 else io.stderr:write("DIFF ", path, "\n") end
  end
end
print(("loaded %d, failed %d, byte-identical re-dump %d"):format(ok, bad, same))
