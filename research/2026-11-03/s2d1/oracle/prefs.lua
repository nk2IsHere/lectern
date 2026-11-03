-- The render-related preferences and project settings the oracle runs with (harness `lua`).
local out = {}
local p = GetPreferences()
for _, k in ipairs(PropertyGetKeys(p)) do
  local ok, v = pcall(PropertyGet, p, k)
  out[tostring(k)] = tostring(v)
end
out["#frame"] = GetFrameNumber()
return out
