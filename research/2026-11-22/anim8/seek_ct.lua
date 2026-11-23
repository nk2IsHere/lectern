-- EXTRA_EVERY code for seek.sh's "<agent>/<substring>" segments: S2A8_CT(agent, sub) is the time of the agent's first
-- controller whose chore's name holds sub (a master cut's own controller too), or nil.
if not rawget(_G, "S2A8_CT") then
  S2A8_CT = function(n, sub)
    local a = AgentFind(n)
    if not a then return nil end
    for _, c in ipairs(AgentGetControllers(a) or {}) do
      local ok, cn = pcall(ResourceGetName, ControllerGetChore(c))
      if ok and cn and string.find(tostring(cn), sub, 1, true) then return ControllerGetTime(c) end
    end
    return nil
  end
end
