-- EXTRA_EVERY code for seek.sh: every frame from one of GW_CHORES' controllers (ControllerFind) passing GW_T0 until
-- GW_AFTER frames after it has gone, emits each of GW_AG's world place and visibility, as "GW" lines (the chore's time, or -1
-- once it has ended). Each later play of the chore starts a new window.
if not rawget(_G, "S2A8_GW") and rawget(_G, "Callback_OnPostUpdate") then
  S2A8_GW = true
  S2A8_GWN = nil
  Callback_OnPostUpdate:Add(function()
    local t
    for _, ch in ipairs(GW_CHORES) do
      local c = ControllerFind(ch)
      if c then t = ControllerGetTime(c) end
    end
    if t and t >= GW_T0 then
      S2A8_GWN = GW_AFTER
    elseif not t and S2A8_GWN then
      S2A8_GWN = S2A8_GWN - 1
      if S2A8_GWN < 0 then S2A8_GWN = nil end
    end
    if not S2A8_GWN or (t and t < GW_T0) then return end
    local s = string.format("GW %d %.4f", GetFrameNumber(), t or -1)
    for _, n in ipairs(GW_AG) do
      local a = AgentFind(n)
      if a then
        local p = AgentGetWorldPos(a)
        s = s .. string.format(" | %s %.3f,%.3f,%.3f %s", n, p.x, p.y, p.z, tostring(not AgentIsHidden(a)))
      end
    end
    H.emit({type = "gw", s = s})
  end)
end
