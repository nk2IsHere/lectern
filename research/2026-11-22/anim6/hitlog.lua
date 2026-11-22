--[[ hitlog.lua: injected into the Ep202 drive (research/2026-11-21/ep204b/mkdrive.py), the same on both sides. Each
call of a combat character damaged function prints the victim, the weapon attack index, Can Interrupt Attack,
its Damaged Chores count and whether it has health ("HIT"); for 30 frames after, the victim place and its
controllers ("HITF"). The damaged functions are named by a property and looked up by name when a hit lands, so
wrapping the globals catches them. ]]
if rawget(_G, "S2R_P") and rawget(_G, "CombatCharacter_Damaged") and not rawget(_G, "A6_HW") then
  A6_HW = true
  A6_F = 0
  local wrap = function(name)
    local f0 = rawget(_G, name)
    if not f0 then return end
    _G[name] = function(v, w)
      local ok, n = pcall(AgentGetName, v)
      n = ok and n or "?"
      local dc = v.mProps and v.mProps["Combat Character - Damaged Chores"]
      local nd = 0
      if dc then local t = ContainerToTable(dc) nd = t and table.getn(t) or 0 end
      S2R_P(string.format("HIT f%d %s by %s idx %s interrupt %s chores %d health %s", GetFrameNumber(), n, name, tostring(w and w.attackIndex), tostring(AgentGetProperty(v, "Combat Character - Can Interrupt Attack")), nd, tostring(PropertyExists(v.mProps, "Health - Current"))))
      A6_V = n
      A6_F = GetFrameNumber()
      return f0(v, w)
    end
  end
  wrap("CombatCharacter_Damaged")
  wrap("CombatSpider_Damaged")
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if not A6_V or f > A6_F + 30 or not AgentExists(A6_V) then return end
    local a = AgentFind(A6_V)
    local p = AgentGetWorldPos(a)
    local s = string.format("HITF f%d %s +%d %.3f,%.3f,%.3f", f, A6_V, f - A6_F, p.x, p.y, p.z)
    for _, c in ipairs(AgentGetControllers(a) or {}) do
      local ok, cn = pcall(ResourceGetName, ControllerGetChore(c))
      s = s .. string.format(" ; %s/%d/%.3f", ok and tostring(cn) or "?", ControllerGetPriority(c), ControllerGetTime(c))
    end
    S2R_P(s)
  end)
end
