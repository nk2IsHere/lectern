--[[ Beacon Town: the cake alone. The crafting table makes only the cake and its sugar, never the pumpkin pie, so
Stampy and Stacy are given the cake ("Give Cake"). ]]
if S2R_P and not rawget(_G, "S2B_CK") then
  S2B_CK = true
  S2R_RPICK = function()
    for _, k in ipairs({"recipe_cake", "recipe_sugar"}) do
      local r = rawget(_G, k)
      if type(r) == "table" then
        local need, ok = {}, true
        for y = 1, 3 do for x = 1, 3 do local w = r[y] and r[y][x] if w then need[w] = (need[w] or 0) + 1 end end end
        for w, n in pairs(need) do local it = Inventory_GetItemFromName("inventory - " .. w) if not it or (it.propValue or 0) < n then ok = false end end
        if ok then S2R_P("RECIPE " .. k) return r end
      end
    end
    S2R_P("RECIPE none") return nil
  end
end
