-- EXTRA_EVERY code for anim8's seek.sh: every frame while CJ_CHORE's controller (ControllerFind) is between CJ_T0
-- and CJ_T1 (or, when JQ_GATE is a function, while it returns a time), emits for each of CJ_AG's agents its world place and rotation, each named joint's world place and
-- rotation (a helper agent attached to the joint in turn) and the agent's controllers with their animations, as
-- "JQ" lines. CJ_AG: {{agent, {joint, ...}}, ...}.
if not rawget(_G, "S2A9_JQ") and rawget(_G, "Callback_OnPostUpdate") then
  S2A9_JQ = true
  Callback_OnPostUpdate:Add(function()
    local t
    if rawget(_G, "JQ_GATE") then
      t = JQ_GATE()
      if not t then return end
    else
      local c = ControllerFind(CJ_CHORE)
      if not c then return end
      t = ControllerGetTime(c)
      if t < CJ_T0 or t > CJ_T1 then return end
    end
    for _, e in ipairs(CJ_AG) do
      local n = e[1]
      local a = AgentFind(n)
      if a then
        if not AgentExists("a9_probe") then
          AgentCreate("a9_probe", "dummy.prop", Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene(n))
        end
        local p0, q0 = AgentGetWorldPos(a), AgentGetWorldRotQuat(a)
        local s = string.format("JQ %d %.5f %s %.5f,%.5f,%.5f q %.5f,%.5f,%.5f,%.5f", GetFrameNumber(), t, n, p0.x, p0.y, p0.z, q0.x, q0.y, q0.z, q0.w)
        for _, j in ipairs(e[2]) do
          AgentAttachToNode("a9_probe", n, j)
          AgentSetPos("a9_probe", Vector(0, 0, 0))
          AgentSetRot("a9_probe", Vector(0, 0, 0))
          local p, q = AgentGetWorldPos("a9_probe"), AgentGetWorldRotQuat("a9_probe")
          s = s .. string.format(" | %s %.5f,%.5f,%.5f q %.5f,%.5f,%.5f,%.5f", j, p.x, p.y, p.z, q.x, q.y, q.z, q.w)
        end
        for _, k in ipairs(AgentGetControllers(a) or {}) do
          local ch = ControllerGetChore(k)
          local ok, cn = pcall(ResourceGetName, ch)
          cn = ok and tostring(cn) or "?"
          local ok2, an = pcall(ControllerGetAnimation, k)
          local ok3, nm = pcall(ResourceGetName, an)
          if ok2 and ok3 and nm then cn = cn .. "|anm:" .. tostring(nm) end
          s = s .. string.format(" ; %s/%d/%.3f/%.3f", cn, ControllerGetPriority(k), ControllerGetTime(k), ControllerGetContribution(k))
        end
        H.emit({type = "jq", s = s})
      end
    end
  end)
end
