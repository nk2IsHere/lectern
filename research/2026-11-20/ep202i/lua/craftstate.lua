local g = {} for r = 1, 3 do local row = "" for c = 1, 3 do row = row .. (Crafting_IsSlotFilled(r, c) and "x" or ".") end g[#g + 1] = row end
local function cnt(k) local it = Inventory_GetItemFromName(k) return it and it.propValue or -1 end
local m = Game_GetMode() local c = CursorGetPos() local u = CursorGetAgent()
return string.format("f=%d mode=%s grid=%s stick=%s string=%s bow=%s cur=%.3f,%.3f under=%s", GetFrameNumber(), m and m.name or "-", table.concat(g, "/"), tostring(cnt("Inventory - Stick")), tostring(cnt("Inventory - String")), tostring(cnt("Inventory - Bow")), c.x, c.y, tostring(u and AgentGetName(u)))
