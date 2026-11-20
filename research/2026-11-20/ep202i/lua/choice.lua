local b = AgentFind("ui_dialog_mouse1")
if not b or AgentIsHidden(b) then return "none" end
local p = AgentGetLogicalScreenPos(b)
CursorSetPos(Vector(p.x, p.y, 0))
local c = CursorGetPos()
return string.format("button=%.3f,%.3f cur=%.3f,%.3f f=%d", p.x, p.y, c.x, c.y, GetFrameNumber())
