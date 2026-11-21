--[[ swapprobe.lua: logs every read of every "Free Build - Dimensions" (GetAgentCenterOffset in Build.lua) with
     the frame, the agent name and whether it still exists, and each game scene start with whether the Control
     Center build agent exists, so the Control Center to montage swap can be compared. ]]
if rawget(_G, "S2B_SP") == nil and rawget(_G, "AgentGetProperty") ~= nil and rawget(_G, "S2R_FN") ~= nil and rawget(_G, "Callback_OnGameSceneStart") ~= nil then
  S2B_SP = AgentGetProperty
  AgentGetProperty = function(a, k, ...)
    local r = S2B_SP(a, k, ...)
    if k == "Free Build - Dimensions" then
      local ok, n = pcall(AgentGetName, a)
      if not ok then n = nil end
      S2R_P("DIM " .. GetFrameNumber() .. " " .. tostring(n) .. " exists=" .. tostring(n ~= nil and AgentExists(n)) .. " value=" .. tostring(r ~= nil))
    end
    return r
  end
  S2B_AC = AgentCreate
  AgentCreate = function(n, ...)
    local r = S2B_AC(n, ...)
    if string.find(tostring(n), "freeBuild_controlPuzzle_block", 1, true) then
      S2R_P("CREATE " .. GetFrameNumber() .. " " .. tostring(n) .. " made=" .. tostring(r ~= nil) .. " exists=" .. tostring(AgentExists(n)) .. " scene=" .. tostring(r and AgentGetScene(r) and ResourceGetName(AgentGetScene(r))))
    end
    return r
  end
  Callback_OnGameSceneStart:Add(function()
    S2R_P("SCENESTART " .. GetFrameNumber() .. " " .. tostring(Game_GetCurrentScript()) .. " cc=" .. tostring(AgentExists("freeBuild_controlPuzzle")))
  end)
  S2R_P("SWAPPROBE installed")
end
