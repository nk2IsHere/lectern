-- One line per frame of Jesse's walk: frame, place, forward, the direct-control
-- keys, the walker's keys and the controllers on him (length, time, weight,
-- priority), emitted in the exe (H.emit) and printed in the port.
local a = "Jesse"
if AgentExists(a) then
  local p = AgentGetWorldPos(a)
  local fw = AgentGetForwardVec(a, true)
  local pr = AgentGetRuntimeProperties(a)
  local function k(n) local v = PropertyGet(pr, n) if type(v) == "number" then return string.format("%.5f", v) end return tostring(v) end
  local cs = {}
  for _, c in pairs(AgentGetControllers(a) or {}) do
    cs[#cs + 1] = string.format("%.3f/%.4f/%.4f/%d", ControllerGetLength(c), ControllerGetTime(c), ControllerGetContribution(c), ControllerGetPriority(c))
  end
  table.sort(cs)
  local line = string.format("WREC %d %.5f %.5f %.5f %.5f %.5f %.5f", GetFrameNumber(), p.x, p.y, p.z, fw.x, fw.y, fw.z) .. " " .. k("Player - Current Direction") .. " " .. k("Player - Current Speed") .. " " .. k("Walk Animator - Lean In") .. " " .. k("Walk Animator - Angular Distance") .. " | " .. table.concat(cs, " ")
  if H then H.emit({ type = "w", s = line }) else print(line) end
end
