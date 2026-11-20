local at = {Bottom = {0.465, 0.592}, MiddleLeft = {0.418, 0.460}, Top = {0.512, 0.398}, BottomRight = {0.543, 0.627}, MiddleRight = {0.564, 0.520}, TopRight = {0.582, 0.426}, confirm = {0.867, 0.491}}
local seq = {"icon:Inventory - Stick", "Bottom", "MiddleLeft", "Top", "Top", "icon:Inventory - String", "BottomRight", "MiddleRight", "MiddleRight", "TopRight", "TopRight", "confirm"}
MCSM_CR = (MCSM_CR or 0) + 1
local s = seq[MCSM_CR]
if not s then return "end" end
local name
if s == "confirm" then name = "ui_crafting_confirmButton"
elseif string.sub(s, 1, 5) == "icon:" then for i = 1, 16 do local b = AgentFind("ui_inventory_icon" .. i) local it = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b) if it and it.key == string.sub(s, 6) then name = "ui_inventory_icon" .. i end end
else name = "obj_logicalCrafting" .. s end
if not name or not AgentFind(name) then return "step " .. MCSM_CR .. " " .. s .. " not found" end
local p = at[s] and Vector(at[s][1], at[s][2], 0) or AgentGetLogicalScreenPos(name)
CursorSetPos(Vector(p.x, p.y, 0))
return string.format("step=%d %s agent=%s at=%.3f,%.3f", MCSM_CR, s, name, p.x, p.y)
