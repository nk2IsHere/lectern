--[[ deflect.lua: in a fight the drive also swings when an enemy projectile that a swing hits back is active within
     3 m (CheckHitEnemyProjectile in WeaponMelee.lua: bIsActive, "Projectile - Can Be Hit"), as a player swings at it;
     the snow admin is stunned only by his snowballs hit back. Uses the attack and release frames. ]]
if rawget(_G, "S2B_DF") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_DF = -100
  Callback_OnPostUpdate:Add(function()
    if not (rawget(_G, "Combat_IsActive") and Combat_IsActive()) or rawget(_G, "Combat_GetAllCharacters") == nil then return end
    local f = GetFrameNumber()
    if f < S2B_DF + 12 or S2R_AR then return end
    local j = Game_GetPlayer()
    if not j then return end
    local jp = AgentGetWorldPos(j)
    for _, c in ipairs(Combat_GetAllCharacters() or {}) do
      if c ~= j and type(c) == "table" and c.weaponInventory then
        for _, w in ipairs(c.weaponInventory) do
          for _, p in ipairs(w.hittableProjectiles or {}) do
            if p.bIsActive and p.mProps and p.mProps["Projectile - Can Be Hit"] and VectorDistance(jp, AgentGetWorldPos(p)) < 3.0 then
              S2B_DF = f
              S2R_AL = f
              S2R_AR = f
              if S2R_P then S2R_P("DEFLECT " .. f) end
              ThreadStart(function() CombatPlayer_AttackPrimary(nil) end)
              return
            end
          end
        end
      end
    end
  end)
end
