--[[ golemhit.lua: injected into the Ep202 drive (research/2026-11-21/ep204b/mkdrive.py) for the Romeo challenge,
the same on both sides. Logs every combat function run (Combat_RunFunction: the damaged and dealt-damage functions
a weapon hit runs, "RUN" with the function and the agent), the magma golem damaged function once ("GOLEM"), and
in a fight swings at IronGolemMagma1 (made the active target) every 25 frames while it is within 3 m of Jesse;
for 20 frames after a swing, the golem place and controllers ("GOLF"). ]]
if rawget(_G, "S2R_P") and rawget(_G, "Combat_RunFunction") and not rawget(_G, "A6_GH") then
  A6_GH = true
  A6_GS = -100
  local run0 = Combat_RunFunction
  Combat_RunFunction = function(func, agent, param)
    local ok, n = pcall(AgentGetName, agent)
    S2R_P(string.format("RUN f%d %s %s", GetFrameNumber(), tostring(func), ok and tostring(n) or "?"))
    return run0(func, agent, param)
  end
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    local g = AgentExists("IronGolemMagma1") and AgentFind("IronGolemMagma1")
    if not g or type(g) ~= "table" then return end
    if not A6_GL and g.mProps then
      A6_GL = true
      S2R_P("GOLEM damaged " .. tostring(g.mProps["Combat Character - Damaged Function"]) .. " health " .. tostring(g.mProps["Health - Current"]))
    end
    if f <= A6_GS + 20 then
      local p = AgentGetWorldPos(g)
      local s = string.format("GOLF f%d +%d %.3f,%.3f,%.3f", f, f - A6_GS, p.x, p.y, p.z)
      for _, c in ipairs(AgentGetControllers(g) or {}) do
        local ok, cn = pcall(ResourceGetName, ControllerGetChore(c))
        s = s .. string.format(" ; %s/%d/%.3f", ok and tostring(cn) or "?", ControllerGetPriority(c), ControllerGetTime(c))
      end
      S2R_P(s)
    end
    if not (Combat_IsActive() and SceneIsActive("ui_combat")) then return end
    local j = Game_GetPlayer()
    if not j or f < A6_GS + 25 then return end
    if VectorDistance(AgentGetWorldPos(j), AgentGetWorldPos(g)) > 3.0 then return end
    A6_GS = f
    AgentSetProperty(j, "Combat Character - Active Target", "IronGolemMagma1")
    S2R_P(string.format("SWING f%d golem", f))
    ThreadStart(function() CombatPlayer_AttackPrimary(nil) end)
  end)
end
