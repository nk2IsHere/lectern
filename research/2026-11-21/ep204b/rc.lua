--[[ rc.lua: the Romeo challenge as a person plays it. In a fight, while a trigger named by S2B_STAND is enabled,
Jesse walks onto the one stood on least (the nearest of those) and neither attacks nor closes in on his target:
stepped on, a stage-1 pressure plate drops its waterfall there and turns its triggers off, and the magma golem
following Jesse walks into the water (UnderneathRomeoChallenge_PressurePlatePressed2); he stays while they are
off, up to 10 s, and leaves a plate whose triggers stay on after 6 s. The crafting table is also offered the
TNT of the challenge (recipe_TNT, a global of UnderneathRomeoChallenge.lua) when the inventory holds its blocks. ]]
S2B_STAND = {"trigger_Stage1PressurePlate_Jesse", "trigger_PressurePlate_Jesse"}
if S2R_P and not rawget(_G, "S2B_STI") then
  S2B_STI = true
  S2B_STOOD = {}
  S2B_RP0 = S2R_RPICK
  S2R_RPICK = function()
    local r = rawget(_G, "recipe_TNT")
    if type(r) == "table" then
      local need, ok = {}, true
      for y = 1, 3 do for x = 1, 3 do local w = r[y] and r[y][x] if w then need[w] = (need[w] or 0) + 1 end end end
      for w, n in pairs(need) do local it = Inventory_GetItemFromName("inventory - " .. w) if not it or (it.propValue or 0) < n then ok = false end end
      if ok then S2R_P("RECIPE recipe_TNT") return r end
    end
    return S2B_RP0()
  end
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if not (Combat_IsActive() and not Game_ModeIsOnStack(eModeQTE)) then S2B_ON = nil S2B_SINCE = nil return end
    local j = Game_GetPlayer()
    if not j then return end
    local jp = AgentGetWorldPos(j)
    local sc = Game_GetScene()
    if type(sc) == "string" then sc = sc .. ".scene" end
    local on, any = {}, false
    for _, a in ipairs(SceneGetAgents(sc) or {}) do
      local n = AgentGetName(a)
      for _, p in ipairs(S2B_STAND) do
        if string.sub(n, 1, string.len(p)) == p and AgentGetProperty(a, "Trigger Enabled") then on[n] = a any = true end
      end
    end
    if S2B_ON and not on[S2B_ON] then
      S2B_SINCE = S2B_SINCE or f
      if f - S2B_SINCE <= 300 then S2R_AL = f S2R_AW = f return end
      S2B_ON = nil
    end
    if not any then S2B_ON = nil S2B_SINCE = nil return end
    if not S2B_ON then
      local best, bk, bd = nil, nil, nil
      for n, a in pairs(on) do
        local k = S2B_STOOD[n] or 0
        local d = VectorDistance(jp, AgentGetWorldPos(a))
        if not best or k < bk or (k == bk and d < bd) then best, bk, bd = n, k, d end
      end
      S2B_ON, S2B_SINCE, S2B_WK = best, nil, -100
      S2B_STOOD[best] = (S2B_STOOD[best] or 0) + 1
      S2R_P("STAND " .. best)
    end
    S2R_AL = f
    S2R_AW = f
    local tp = AgentGetWorldPos(on[S2B_ON])
    local dx, dz = tp.x - jp.x, tp.z - jp.z
    if dx * dx + dz * dz > 0.0625 then
      if f >= S2B_WK + 15 then S2B_WK = f PathAgentTo(j, tp) end
    else
      S2B_SINCE = S2B_SINCE or f
      if f - S2B_SINCE > 180 then S2B_ON = nil end
    end
  end)
end
