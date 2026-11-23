--[[ Beacon Town: both given ("Give Both"). While the inventory holds the pumpkin pie but no cake, Stampy and Stacy
are left out of the drive’s pick, so the cake is made before they are visited with the pie; the single gifts are
answers to avoid and Stampy and Stacy’s verb is “Give Both” once it shows (alt.lua after this file; a use takes the
agent’s verbs in turn otherwise). ]]
S2B_AVOID = {"Give Pie", "Give Cake"}
S2B_VERB = {obj_logicalStampyStacy = "Give Both"}
if S2R_PICK and not rawget(_G, "S2B_BOTH") then
  S2B_BOTH = true
  S2B_PICK0 = S2R_PICK
  S2R_PICK = function()
    local function n(k) local it = Inventory_GetItemFromName(k) return it and (it.propValue or 0) or 0 end
    if n("inventory - pumpkin pie") > 0 and n("inventory - cake") == 0 then
      local u = S2R_USED["obj_logicalStampyStacy"] S2R_USED["obj_logicalStampyStacy"] = 1000
      local a, b = S2B_PICK0() S2R_USED["obj_logicalStampyStacy"] = u return a, b
    end
    return S2B_PICK0()
  end
end
