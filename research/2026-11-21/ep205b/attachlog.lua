--[[ attachlog.lua: logs each AgentAttach and AgentCreate of a light composer look dummy: the frame, whether the
     child is found by name at the call, and its parent right after, plus later detaches of it. ]]
if rawget(_G, "S2B_AL") == nil and rawget(_G, "AgentAttach") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_AL = AgentAttach
  AgentAttach = function(c, p, ...)
    local cn = type(c) == "string" and c or (pcall(AgentGetName, c) and AgentGetName(c))
    local dummy = cn and string.find(tostring(cn), "_lookDummy", 1, true)
    local found = dummy and AgentFind(c) ~= nil
    local r = S2B_AL(c, p, ...)
    if dummy then
      local par = AgentFind(c) and AgentGetParent(c)
      S2R_P("ATTACH " .. GetFrameNumber() .. " " .. tostring(cn) .. " found=" .. tostring(found) .. " to=" .. tostring(p and (pcall(AgentGetName, p) and AgentGetName(p))) .. " nargs=" .. select("#", ...) .. " parentAfter=" .. tostring(par and AgentGetName(par)))
    end
    return r
  end
  S2B_AC2 = AgentCreate
  AgentCreate = function(n, ...)
    local r = S2B_AC2(n, ...)
    if string.find(tostring(n), "_lookDummy", 1, true) then
      S2R_P("CREATEDUMMY " .. GetFrameNumber() .. " " .. tostring(n) .. " made=" .. tostring(r ~= nil) .. " found=" .. tostring(AgentFind(n) ~= nil) .. " nargs=" .. select("#", ...))
    end
    return r
  end
end
--[[ and each frame the look dummies parent, logged when it changes (Jesse and Radar). ]]
if rawget(_G, "S2B_AP") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_AP = {}
  Callback_OnPostUpdate:Add(function()
    for _, n in ipairs({"lightrig_CC_jesse_lookDummy", "lightrig_CC_radar_lookDummy"}) do
      local d = AgentFind(n)
      local par = d and AgentGetParent(d)
      local s = tostring(d ~= nil) .. "/" .. tostring(par and AgentGetName(par))
      if S2B_AP[n] ~= s then
        S2B_AP[n] = s
        S2R_P("DUMMYPARENT " .. GetFrameNumber() .. " " .. n .. " " .. s .. " script=" .. tostring(ScriptManagerGetCurrentScriptName()))
      end
    end
  end)
end
--[[ and the agent setup of each look dummy, with its parent at that moment. ]]
if rawget(_G, "S2B_SU") == nil and rawget(_G, "EngineAddOnAgentSetupCallback") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_SU = true
  EngineAddOnAgentSetupCallback(function(a)
    local ok, n = pcall(AgentGetName, a)
    if ok and n and string.find(n, "_lookDummy", 1, true) then
      local p = AgentGetParent(a)
      S2R_P("SETUPDUMMY " .. GetFrameNumber() .. " " .. n .. " parent=" .. tostring(p and AgentGetName(p)))
    end
  end)
end
