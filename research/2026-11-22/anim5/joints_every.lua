-- EXTRA_EVERY code for research/2026-11-21/ep204/run_exe.sh: every JW_EVERY frames from JW_F0 to JW_F1 emits
-- each of JW_AG's named joints' world place and rotation (a helper agent attached to the joint in turn) and the
-- agent's controllers, as "JW" lines. JW_AG: {{agent, {joint, ...}}, ...}.
if not rawget(_G, "S2A5_JW") and rawget(_G, "Callback_OnPostUpdate") then
  S2A5_JW = true
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if f < JW_F0 or f > JW_F1 or f % JW_EVERY ~= 0 then return end
    for _, e in ipairs(JW_AG) do
      local n = e[1]
      local a = AgentFind(n)
      if a then
        if not AgentExists("a5_probe") then
          AgentCreate("a5_probe", "dummy.prop", Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene(n))
        end
        local s = string.format("JW %d %s", f, n)
        for _, j in ipairs(e[2]) do
          AgentAttachToNode("a5_probe", n, j)
          AgentSetPos("a5_probe", Vector(0, 0, 0))
          AgentSetRot("a5_probe", Vector(0, 0, 0))
          local p, r = AgentGetWorldPos("a5_probe"), AgentGetWorldRotQuat("a5_probe")
          s = s .. string.format(" | %s %.4f,%.4f,%.4f q %.4f,%.4f,%.4f,%.4f", j, p.x, p.y, p.z, r.x, r.y, r.z, r.w)
        end
        for _, c in ipairs(AgentGetControllers(a) or {}) do
          local ch = ControllerGetChore(c)
          local ok, cn = pcall(ResourceGetName, ch)
          cn = ok and tostring(cn) or "?"
          if cn == "nil" or cn == "?" then
            local ok2, an = pcall(ControllerGetAnimation, c)
            local ok3, nm = pcall(ResourceGetName, an)
            cn = (ok2 and ok3 and nm) and ("anm:" .. tostring(nm)) or cn
          end
          s = s .. string.format(" ; %s/%d/%.3f/%.3f", cn, ControllerGetPriority(c), ControllerGetTime(c), ControllerGetContribution(c))
        end
        H.emit({type = "jw", s = s})
      end
    end
  end)
end
