-- EXTRA_EVERY prefix for gen/ep205c.txt: A9_CT() is the time of Petra's nameless priority-9900 controller (the
-- (manning) master cut, 17.3 s long, of cs_goodbyesSuck_4, which ControllerFind does not name) once frame 9100 is passed, else -1;
-- joints_q.lua logs Petra, BeaconPerson8 and BeaconPerson10 while it is in 2.4-3.0 s or 16.4-16.9 s.
A9_CT = function()
  if GetFrameNumber() < 9100 then return -1 end
  local a = AgentFind("Petra")
  if not a then return -1 end
  for _, k in ipairs(AgentGetControllers(a) or {}) do
    if ControllerGetPriority(k) == 9900 and math.abs(ControllerGetLength(k) - 17.3) < 0.01 then
      local ok, n = pcall(ResourceGetName, ControllerGetChore(k))
      if not ok or n == nil then return ControllerGetTime(k) end
    end
  end
  return -1
end
JQ_GATE = function()
  local t = A9_CT()
  if (t >= 2.4 and t <= 3.0) or (t >= 16.4 and t <= 16.9) then return t end
  return nil
end
CJ_AG = {{"Petra", {"Head", "Root"}}, {"BeaconPerson8", {}}, {"BeaconPerson10", {}}}
