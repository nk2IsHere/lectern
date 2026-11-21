--[[ openattach.lua: inside EngineOnSceneOpenFinished of Beacon Town Twisted: an existing scene agent
     (audio_eventEmitter03) attached to Jesse, a new dummy made and attached, and a new dummy made there but
     attached two frames later; their parents and the first dummy position are logged for 5 frames. ]]
if rawget(_G, "S2B_OA") == nil and rawget(_G, "EngineOnSceneOpenFinished") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_OA = EngineOnSceneOpenFinished
  EngineOnSceneOpenFinished = function(sc, ...)
    local r = S2B_OA(sc, ...)
    if AgentExists("Jesse") and AgentExists("audio_eventEmitter03") and not S2B_OAD then
      S2B_OAD = GetFrameNumber()
      AgentAttach("audio_eventEmitter03", AgentFind("Jesse"), false)
      AgentCreate("probe_openDummy", "dummy.prop", nil, nil, AgentGetScene("Jesse"))
      AgentAttach("probe_openDummy", AgentFind("Jesse"), false)
      AgentCreate("probe_openLate", "dummy.prop", nil, nil, AgentGetScene("Jesse"))
      S2R_P("OPENATTACH " .. GetFrameNumber() .. " done")
    end
    return r
  end
end
if rawget(_G, "S2B_OP") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_OP = 0
  Callback_OnPostUpdate:Add(function()
    if S2B_OAD and S2B_OP < 5 then
      S2B_OP = S2B_OP + 1
      if S2B_OP == 3 then AgentAttach("probe_openLate", AgentFind("Jesse"), false) end
      local function par(n) local d = AgentFind(n) local p = d and AgentGetParent(d) return tostring(d ~= nil) .. "/" .. tostring(p and AgentGetName(p)) end
      local q = AgentGetWorldPos("probe_openDummy")
      S2R_P("OPENPARENT " .. GetFrameNumber() .. " emitter=" .. par("audio_eventEmitter03") .. " dummy=" .. par("probe_openDummy") .. " late=" .. par("probe_openLate") .. string.format(" dummypos=%.2f,%.2f,%.2f", q.x, q.y, q.z))
    end
  end)
end
