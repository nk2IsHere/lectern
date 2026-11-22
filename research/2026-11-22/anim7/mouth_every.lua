-- EXTRA_EVERY code for research/2026-11-21/ep205b/run_exe.sh: every frame from MW_F0 to MW_F1 emits each of MW_AG's
-- "Style Idle" and "Style Idle2", "Speaker - Mouth Shape", the mouth meshes whose "Mesh <skeleton>_mouth<shape> - Visible" is true, and the
-- agent's controllers (chore or clip, priority, time, contribution), as "MW" lines. MW_AG: {{agent, mesh stem}, ...}.
if not rawget(_G, "S2A7_MW") and rawget(_G, "Callback_OnPostUpdate") then
  S2A7_MW = true
  local shapes = {"AA", "AH", "Default", "EE", "FV", "Happy", "HappyB", "HappyC", "I", "LL", "MM", "NN", "None", "O",
    "SH", "SS", "Scared", "TH", "U"}
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if f < MW_F0 or f > MW_F1 then return end
    for _, e in ipairs(MW_AG) do
      local a = AgentFind(e[1])
      if a then
        local s = string.format("MW %d %s style=[%s|%s] shape=%s vis[", f, e[1], tostring(AgentGetProperty(a, "Style Idle")),
          tostring(AgentGetProperty(a, "Style Idle2")), tostring(AgentGetProperty(a, "Speaker - Mouth Shape")))
        for _, sh in ipairs(shapes) do
          if AgentGetProperty(a, "Mesh " .. e[2] .. "_mouth" .. sh .. " - Visible") == true then s = s .. sh .. " " end
        end
        s = s .. "]"
        for _, c in ipairs(AgentGetControllers(a) or {}) do
          local ch = ControllerGetChore(c)
          local ok, cn = pcall(ResourceGetName, ch)
          cn = ok and tostring(cn) or "?"
          if cn == "nil" or cn == "?" then
            local ok2, an = pcall(ControllerGetAnimation, c)
            local ok3, nm = pcall(ResourceGetName, an)
            cn = (ok2 and ok3 and nm) and ("anm:" .. tostring(nm)) or cn
          end
          s = s .. string.format(" ; %s/%d/%.4f/%.3f", cn, ControllerGetPriority(c), ControllerGetTime(c), ControllerGetContribution(c))
        end
        H.emit({type = "mw", s = s})
      end
    end
  end)
end
