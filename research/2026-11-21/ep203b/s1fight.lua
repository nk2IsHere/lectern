--[[ s1fight.lua: Ep102 Nether transition ghast fight, each fireball swatted back (GhastProjectileHit) once within 4 m of Jesse: each frame the fireball (place, hidden, terminated), the ghast (health, firing, damaged) and the health of Jesse and the game mode (FB lines); each done-moving call for the fireball (CB) and each physics mover call (PHYS). Kept in S1LOG (the harness reads it back at the end) and printed. ]]
if rawget(_G, "S1FB") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "CombatGhast_FireballFinishedMoving") ~= nil then
  S1FB = true
  S1LOG = {} local function P(s) S1LOG[#S1LOG + 1] = s print(s) end
  local function v(p) return p and string.format("%.3f,%.3f,%.3f", p.x, p.y, p.z) or "-" end
  local cb = CombatGhast_FireballFinishedMoving
  CombatGhast_FireballFinishedMoving = function(n) P("CB " .. GetFrameNumber() .. " " .. tostring(n)) return cb(n) end
  for _, fname in ipairs({"PhysicsMoveAgentToBySpeed", "PhysicsMoveAgentToByTime", "PhysicsStopMovingAgent"}) do
    local orig = _G[fname]
    _G[fname] = function(a, b, c, d, e) P("PHYS " .. GetFrameNumber() .. " " .. fname .. " " .. tostring(AgentGetName(a)) .. " " .. v(b)) return orig(a, b, c, d, e) end
  end
  Callback_OnPostUpdate:Add(function()
    local fb = AgentExists("fx_fireballGhast_Ghast") and AgentFind("fx_fireballGhast_Ghast")
    local g = AgentExists("Ghast") and AgentFind("Ghast")
    if not fb or not g then return end
    local j = Game_GetPlayer()
    if j and not AgentIsHidden(fb) and not fb.bTerminated and not g.bCombatDamaged and S1FB_SW ~= fb.updateThread and VectorDistance(AgentGetWorldPos(fb), AgentGetWorldPos(j)) < 4 then
      S1FB_SW = fb.updateThread
      P("SWAT " .. GetFrameNumber())
      ThreadStart(function() GhastProjectileHit("Ghast") end)
    end
    P("FB " .. GetFrameNumber() .. " " .. v(AgentGetWorldPos(fb)) .. " hid=" .. tostring(AgentIsHidden(fb)) .. " term=" .. tostring(fb.bTerminated) .. " | ghast hp=" .. tostring(g.mProps["Health - Current"]) .. " firing=" .. tostring(g.bGhastFiring) .. " dmg=" .. tostring(g.bCombatDamaged) .. " | jesse hp=" .. tostring(j and j.mProps["Health - Current"]) .. " | mode=" .. tostring(Game_GetMode() and Game_GetMode().name))
  end)
end
