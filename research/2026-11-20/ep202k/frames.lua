local inv = function(n) local it = Inventory_GetItemFromName("Inventory - " .. n) return it and it.propValue end
local s = ""
if AgentExists("group_logicalItemFrames") then
  s = "grp=" .. tostring(AgentGetProperty("group_logicalItemFrames", "Group - Visible"))
  for i = 1, 5 do
    local a = AgentFind("obj_logicalItemFrame" .. i)
    if a then
      s = s .. " f" .. i .. "=" .. (AgentIsHidden(a) and "H" or "v") .. (AgentGetProperty(a, "Game Selectable") and "s" or "-") .. ((a.dot and a.dot.valid) and "D" or "-") .. (AgentIsOnScreen(a) and "o" or "-")
    end
  end
end
local m = Game_GetMode()
local sel = Reticle_GetSelectedAgent and Reticle_GetSelectedAgent()
return s .. " eyes=" .. tostring(inv("Spider Eye")) .. " dia=" .. tostring(inv("Diamond")) .. " mode=" .. tostring(m and m.name) .. " sel=" .. tostring(sel and AgentGetName(sel))
