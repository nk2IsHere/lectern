-- EXTRA_EVERY code for seek.sh: every frame while CJ_CHORE's controller (ControllerFind) is between CJ_T0 and CJ_T1,
-- emits its time and each of CJ_AG's agents' world place and named joints' world places (a helper agent attached to
-- each joint in turn) and the agent's controllers, as "CJ" lines. CJ_AG: {{agent, {joint, ...}}, ...}.
if not rawget(_G, "S2A8_CJ") and rawget(_G, "Callback_OnPostUpdate") then
  S2A8_CJ = true
  Callback_OnPostUpdate:Add(function()
    local c = ControllerFind(CJ_CHORE)
    if not c then return end
    local t = ControllerGetTime(c)
    if t < CJ_T0 or t > CJ_T1 then return end
    for _, e in ipairs(CJ_AG) do
      local n = e[1]
      local a = AgentFind(n)
      if a then
        if not AgentExists("a8_probe") then
          AgentCreate("a8_probe", "dummy.prop", Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene(n))
        end
        local p0, q0 = AgentGetWorldPos(a), AgentGetWorldRotQuat(a)
        local s = string.format("CJ %d %.5f %s %.4f,%.4f,%.4f q %.4f,%.4f,%.4f,%.4f", GetFrameNumber(), t, n, p0.x, p0.y, p0.z, q0.x, q0.y, q0.z, q0.w)
        for _, j in ipairs(e[2]) do
          AgentAttachToNode("a8_probe", n, j)
          AgentSetPos("a8_probe", Vector(0, 0, 0))
          AgentSetRot("a8_probe", Vector(0, 0, 0))
          local p = AgentGetWorldPos("a8_probe")
          s = s .. string.format(" | %s %.4f,%.4f,%.4f", j, p.x, p.y, p.z)
        end
        for _, k in ipairs(AgentGetControllers(a) or {}) do
          local ch = ControllerGetChore(k)
          local ok, cn = pcall(ResourceGetName, ch)
          cn = ok and tostring(cn) or "?"
          if cn == "nil" or cn == "?" then
            local ok2, an = pcall(ControllerGetAnimation, k)
            local ok3, nm = pcall(ResourceGetName, an)
            cn = (ok2 and ok3 and nm) and ("anm:" .. tostring(nm)) or cn
          end
          s = s .. string.format(" ; %s/%d/%.3f/%.3f", cn, ControllerGetPriority(k), ControllerGetTime(k), ControllerGetContribution(k))
        end
        H.emit({type = "cj", s = s})
      end
    end
  end)
end
