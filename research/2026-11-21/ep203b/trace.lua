--[[ trace.lua: injected into Ep202 drive (mkdrive.py) for Ep203 hallway spider fight: each frame the spiders exist in a fight, one line with the place, facing, target and attack state of Jesse and each spider. (a block comment: mkdrive.py joins the lines) ]]
if rawget(_G, "S2T_TR") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "CombatPlayer_AttackPrimary") ~= nil then
  S2T_TR = 0
  local function n4(v) return string.format("%.4f", v or 0) end
  local function st(a)
    local p = AgentGetWorldPos(a)
    local fw = AgentGetForwardVec(a, true)
    local s = n4(p.x) .. "," .. n4(p.y) .. "," .. n4(p.z) .. " f" .. n4(fw.x) .. "," .. n4(fw.z)
    s = s .. " t=" .. tostring(AgentGetProperty(a, "Combat Character - Active Target"))
    s = s .. " ft=" .. tostring(a.bIsFacingTarget) .. " at=" .. n4(a.angleToTarget)
    s = s .. " hp=" .. tostring(AgentGetProperty(a, "Health - Current"))
    s = s .. " cd=" .. n4(a.timeSinceLastDistanceCheck)
    s = s .. " lp=" .. tostring(AgentGetProperty(a, "Combat Spider - Is Leaping")) .. " la=" .. tostring(a.lockAttack) .. " dm=" .. tostring(a.bCombatDamaged)
    local w = a.currentWeapon
    s = s .. " wc=" .. tostring(w and w.mController and ControllerIsPlaying(w.mController) or false)
    s = s .. " la2=" .. n4(w and w.mLastAttackTime)
    s = s .. " ce=" .. tostring(AgentGetProperty(a, "Combat Character - Enabled"))
    if a.moveDir then s = s .. " md=" .. n4(a.moveDir.x) .. "," .. n4(a.moveDir.z) end
    return s
  end
  Callback_OnPostUpdate:Add(function()
    if not AgentExists("Spider01") or not Game_ModeIsOnStack(eModeCombat) then return end
    S2T_TR = S2T_TR + 1
    local j = Game_GetPlayer()
    local out = "TR " .. S2T_TR .. " " .. GetFrameNumber() .. " " .. n4(GetTotalTime()) .. " | J " .. st(j)
    for _, n in ipairs({"Spider01", "Spider02", "Spider03"}) do
      if AgentExists(n) then out = out .. " | " .. n .. " " .. st(AgentFind(n)) end
    end
    if S2R_P then S2R_P(out) else print(out) end
  end)
end
