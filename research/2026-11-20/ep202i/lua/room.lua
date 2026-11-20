local function n(a) if a then return AgentGetName(a) end return "-" end
local function lp(name) local a = AgentFind(name) if not a then return "nil" end local p = AgentGetLogicalScreenPos(a) return string.format("%.3f,%.3f%s", p.x, p.y, AgentIsHidden(a) and "h" or "") end
local cam = SceneGetCamera(Game_GetScene()) local cp = AgentGetWorldPos(cam) local cr = AgentGetWorldRot(cam)
local j = Game_GetPlayer() local jp = AgentGetWorldPos(j) local jr = AgentGetWorldRot(j)
local rp = ReticleController_GetScreenPos() local c = CursorGetPos()
local st = AgentFind("obj_logicalStatue") local d = "-"
for _, a in ipairs(ReticleSelection_GetUseables() or {}) do if a == st and a.dot then local p = AgentGetLogicalScreenPos(a.dot) d = string.format("%.3f,%.3f,%s", p.x, p.y, tostring(a.dot.valid)) end end
local v = {} for _, x in ipairs(ReticleVerbs_GetAvailableVerbs() or {}) do v[#v + 1] = tostring(x.Text) .. "~" .. tostring(x.Direction) end
local m = Game_GetMode()
return string.format("f=%d mode=%s cam=%s cp=%.3f,%.3f,%.3f cr=%.2f,%.2f,%.2f j=%.3f,%.3f,%.3f jr=%.2f,%.2f,%.2f rp=%.3f,%.3f cur=%.3f,%.3f dot=%s sel=%s under=%s i1=%s i2=%s i3=%s i4=%s verbs=%s", GetFrameNumber(), m and m.name or "-", n(cam), cp.x, cp.y, cp.z, cr.x, cr.y, cr.z, jp.x, jp.y, jp.z, jr.x, jr.y, jr.z, rp.x, rp.y, c.x, c.y, d, n(Reticle_GetSelectedAgent()), n(AgentAtLogicalScreenPos(rp)), lp("ui_reticle_icon1"), lp("ui_reticle_icon2"), lp("ui_reticle_icon3"), lp("ui_reticle_icon4"), table.concat(v, ","))
