if rawget(_G, "S2E5_RP") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "Crafting_AddRecipe") ~= nil then
  S2E5_RP = true
  S2E5_PICK = function()
    local recipes
    local i = 1
    while true do
      local n, v = debug.getupvalue(Crafting_AddRecipe, i)
      if not n then break end
      if type(v) == "table" and type(v[1]) == "table" and v[1].recipe then recipes = v end
      i = i + 1
    end
    if not recipes then return nil end
    for _, x in ipairs(recipes) do
      if not x.bHideRecipe then
        local have = x.title and Inventory_GetItemFromName(string.lower(x.title))
        if not (have and (have.propValue or 0) > 0) then
          local need, ok = {}, true
          for y = 1, 3 do
            for c = 1, 3 do
              local w = x.recipe[y] and x.recipe[y][c]
              if w then need[w] = (need[w] or 0) + 1 end
            end
          end
          for w, n in pairs(need) do
            local it = Inventory_GetItemFromName("inventory - " .. w)
            if not it or (it.propValue or 0) < n then ok = false end
          end
          if ok then
            if S2R_P then S2R_P("RECIPE " .. tostring(x.title)) end
            return x.recipe
          end
        end
      end
    end
    return nil
  end
  Callback_OnPostUpdate:Add(function()
    if rawget(_G, "S2R_RPICK") ~= nil and S2R_RPICK ~= S2E5_PICK then S2R_RPICK = S2E5_PICK end
  end)
end
if rawget(_G, "S2E5_PK") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil then
  S2E5_PK = 0
  Callback_OnPostUpdate:Add(function()
    if rawget(_G, "eModePeek") and Game_GetMode() == eModePeek then
      S2E5_PK = S2E5_PK + 1
      local sel = AgentGetProperty("logic_peek", "Peek - Selected Dialog")
      if S2E5_PK >= 600 and S2E5_PK < 100000 and sel and sel ~= "" and not Peek_IsTransitioning() then
        S2E5_PK = 100000
        if S2R_P then S2R_P("PEEKSELECT " .. tostring(sel)) end
        ThreadStart(function() Peek_OnSelect({}) end)
      end
    else
      S2E5_PK = 0
    end
  end)
end
