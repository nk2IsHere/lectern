-- EXTRA_EVERY code: counts QTE_UI_Init calls (wrapping the global once it exists) and emits each with the in-world
-- right arrow's rotation at the call ("QI" lines); A9_RT() restores that arrow and returns its rotation before and
-- after, then sets it back.
if not rawget(_G, "A9_QI") and rawget(_G, "QTE_UI_Init") then
  A9_QI = 0
  local f = QTE_UI_Init
  QTE_UI_Init = function(scene, ...)
    A9_QI = A9_QI + 1
    local a = AgentFind("ui_quicktimeEventInWorld_arrowRight")
    H.emit({type = "qi", s = "QI " .. A9_QI .. " frame " .. GetFrameNumber() .. " exists " .. tostring(a ~= nil) .. " rot " .. (a and tostring(AgentGetRot(a).y) or "-")})
    return f(scene, ...)
  end
end
A9_RT = function()
  local a = AgentFind("ui_quicktimeEventInWorld_arrowRight")
  if not a then return "none", A9_QI end
  local r0 = AgentGetRot(a)
  AgentRestore(a)
  local r1 = AgentGetRot(a)
  AgentSetRot(a, r0)
  return r0.y, r1.y, A9_QI
end
