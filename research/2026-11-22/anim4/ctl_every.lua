-- EXTRA_EVERY code for research/2026-11-21/ep204/run_exe.sh: every CTL_EVERY frames from CTL_F0 to CTL_F1 emits
-- each of CTL_AG's controllers (chore or clip name, priority, length, time, contribution) and the head's world
-- rotation, as one "CTL" line.
if not rawget(_G, "S2A4_CTL") and rawget(_G, "Callback_OnPostUpdate") then
  S2A4_CTL = true
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if f < CTL_F0 or f > CTL_F1 or f % CTL_EVERY ~= 0 then return end
    for _, n in ipairs(CTL_AG) do
      local a = AgentFind(n)
      if a then
        local p = AgentGetWorldPos(a)
        local s = string.format("CTL %d %s pos %.3f,%.3f,%.3f sty=%s", f, n, p.x, p.y, p.z, tostring(AgentGetProperty(a, "Style Idle")))
        for _, c in ipairs(AgentGetControllers(a) or {}) do
          local ch = ControllerGetChore(c)
          local ok, cn = pcall(ResourceGetName, ch)
          cn = ok and tostring(cn) or "?"
          if cn == "nil" or cn == "?" then
            local ok2, an = pcall(ControllerGetAnimation, c)
            local ok3, nm = pcall(ResourceGetName, an)
            cn = (ok2 and ok3 and nm) and ("anm:" .. tostring(nm)) or cn
          end
          s = s .. string.format(" | %s/%d/%.3f/%.3f/%.3f", cn, ControllerGetPriority(c), ControllerGetLength(c), ControllerGetTime(c), ControllerGetContribution(c))
        end
        H.emit({type = "cw", s = s})
      end
    end
  end)
end
