--[[ ghast.lua: injected into Ep202's drive (mkdrive.py) for Ep203's maze return: each frame of a fight, a sword swing at the ghast whose hittable projectile is within 3 m of Jesse, that ghast made the target (WeaponMelee.lua hits back only the target's projectiles). (a block comment: mkdrive.py joins the lines) ]]
if rawget(_G, "S2G3_GH") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "CombatPlayer_AttackPrimary") ~= nil then
  S2G3_GH = 0
  Callback_OnPostUpdate:Add(function()
    S2G3_GH = S2G3_GH + 1
    if not SceneIsActive("ui_combat") then return end
    local j = Game_GetPlayer()
    if not j then return end
    local jp = AgentGetWorldPos(j)
    local names = {"SuperGhast"}
    for i = 1, 16 do names[#names + 1] = string.format("Ghast%02d", i) end
    for _, n in ipairs(names) do
      local g = AgentExists(n) and AgentFind(n)
      if g and type(g) == "table" and g.weaponInventory then
        for _, w in ipairs(g.weaponInventory) do
          for _, p in ipairs(w.hittableProjectiles or {}) do
            if p.bIsActive and VectorDistance(jp, AgentGetWorldPos(p)) < 3.0 and S2G3_GH >= (S2G3_GA or -100) + 10 then
              S2G3_GA = S2G3_GH
              AgentSetProperty(j, "Combat Character - Active Target", n)
              if S2R_P then S2R_P("DEFLECT " .. n .. " " .. AgentGetName(p)) end
              ThreadStart(function() CombatPlayer_AttackPrimary(nil) end)
              return
            end
          end
        end
      end
    end
  end)
end
