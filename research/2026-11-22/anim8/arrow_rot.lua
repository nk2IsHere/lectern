-- EXTRA_EVERY code: every frame an in-world QTE arrow shows, and every 300 frames, emits each in-world arrow's local
-- and world rotation, world place and controller count ("AR" lines): is the PlayAnimation arrowCurved clips' mover
-- on the arrow (its local rotation the clip's) or not (QTE_UI_Init's AgentSetRot)?
if not rawget(_G, "S2A8_AR") and rawget(_G, "Callback_OnPostUpdate") then
  S2A8_AR = true
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    local s = ""
    local shown = false
    for _, d in ipairs({"Up", "Down", "Left", "Right"}) do
      local a = AgentFind("ui_quicktimeEventInWorld_arrow" .. d)
      if a then
        local r, q, p = AgentGetRot(a), AgentGetWorldRotQuat(a), AgentGetWorldPos(a)
        local n = #(AgentGetControllers(a) or {})
        if not AgentIsHidden(a) then shown = true end
        s = s .. string.format(" | %s rot %.2f,%.2f,%.2f q %.4f,%.4f,%.4f,%.4f p %.3f,%.3f,%.3f n %d vis %s", d, r.x, r.y, r.z,
          q.x, q.y, q.z, q.w, p.x, p.y, p.z, n, tostring(not AgentIsHidden(a)))
      end
    end
    if s ~= "" and (shown or f % 300 == 0) then H.emit({type = "ar", s = "AR " .. f .. s}) end
  end)
end
