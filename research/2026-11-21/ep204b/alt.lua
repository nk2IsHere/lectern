--[[ alt.lua: after a file that sets S2B_AVOID (choice texts) and optionally S2B_VERB (agent = verb text) and
S2B_FIRST (agents the free walk tries last: marked tried once): the drive answers the least-tried text first, so an
avoided text, counted 9 here, is taken only when nothing else shows. Each text is also counted in the form the port
reads a Lua-set string back (every byte over 127 as its own two-byte character: docs/areas/s2.md Open items). ]]
if S2R_P and not rawget(_G, "S2B_ALT") then
  S2B_ALT = true
  S2R_CC = S2R_CC or {}
  local twice = function(s) return (string.gsub(s, "[\128-\255]", function(c) local b = string.byte(c) return string.char(192 + math.floor(b / 64), 128 + b % 64) end)) end
  for _, t in ipairs(rawget(_G, "S2B_AVOID") or {}) do S2R_CC[t] = 9 S2R_CC[twice(t)] = 9 end
  for a, v in pairs(rawget(_G, "S2B_VERB") or {}) do S2R_VERB[a] = v end
  for _, a in ipairs(rawget(_G, "S2B_LAST") or {}) do S2R_USED[a] = 1 end
  S2R_P("ALT seeded " .. table.getn(rawget(_G, "S2B_AVOID") or {}))
end
