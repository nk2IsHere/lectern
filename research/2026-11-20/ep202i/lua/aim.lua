local target = MCSM_AIM or "obj_logicalStatue"
local p
local icons = {South = "ui_reticle_icon1", East = "ui_reticle_icon2", North = "ui_reticle_icon3", West = "ui_reticle_icon4"}
if MCSM_VERB then for _, x in ipairs(ReticleVerbs_GetAvailableVerbs() or {}) do if x.Text == MCSM_VERB then p = AgentGetLogicalScreenPos(icons[x.Direction]) end end
else local t = AgentFind(target) for _, a in ipairs(ReticleSelection_GetUseables() or {}) do if a == t and a.dot then p = AgentGetLogicalScreenPos(a.dot) end end end
if not p then return "none" end
local c = CursorGetPos() local r = ReticleController_GetScreenPos()
CursorSetPos(Vector(c.x + p.x - r.x, c.y + p.y - r.y, 0))
return string.format("to=%.3f,%.3f cur=%.3f,%.3f ret=%.3f,%.3f set=%.3f,%.3f", p.x, p.y, c.x, c.y, r.x, r.y, CursorGetPos().x, CursorGetPos().y)
