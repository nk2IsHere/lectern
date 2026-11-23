-- EXTRA_EVERY prefix for gen/ep205w.txt: the goodbyes' choice answered by its third button (the first two counted as
-- tried by the drive), and joints_q.lua's gate: the two frame windows of the (manning) cut and cs_goodbyesSuck_10's
-- 7.5-7.8 s.
S2R_CC = rawget(_G, "S2R_CC") or {}
S2R_CC["You could go with her."] = 99
S2R_CC["It’ll be rough out there."] = 99
JQ_GATE = function()
  local f = GetFrameNumber()
  if (f >= 9165 and f <= 9190) or (f >= 9585 and f <= 9606) then return f end
  local c = ControllerFind("env_beaconTownTwisted_return_cs_goodbyesSuck_10.chore")
  if c then
    local t = ControllerGetTime(c)
    if t >= 7.5 and t <= 7.8 then return t end
  end
  return nil
end
CJ_AG = {{"Petra", {"Head", "Root"}}, {"BeaconPerson8", {}}, {"BeaconPerson10", {}}, {"Lukas", {"Head", "neck"}}}
