-- EXTRA_EVERY code for research/2026-11-21/ep205b/run_exe.sh: every frame while ControllerFind(PW_CHORE) finds a
-- controller (and from PW_F0 to PW_F1), emits that controller's time and each of PW_AG's world place and rotation,
-- as "PW" lines; also each frame's chore names Jesse's controllers play, so a nested or master cut shows.
if not rawget(_G, "S2A7_PW") and rawget(_G, "Callback_OnPostUpdate") then
  S2A7_PW = true
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if f < PW_F0 or f > PW_F1 then return end
    local c = ControllerFind(PW_CHORE)
    if not c then return end
    local s = string.format("PW %d %s %.4f", f, PW_CHORE, ControllerGetTime(c))
    for _, n in ipairs(PW_AG) do
      local a = AgentFind(n)
      if a then
        local p, q = AgentGetWorldPos(a), AgentGetWorldRotQuat(a)
        s = s .. string.format(" | %s %.4f,%.4f,%.4f q %.4f,%.4f,%.4f,%.4f", n, p.x, p.y, p.z, q.x, q.y, q.z, q.w)
      end
    end
    H.emit({type = "pw", s = s})
  end)
end
