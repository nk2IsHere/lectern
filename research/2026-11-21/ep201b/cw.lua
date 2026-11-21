--[[ cw.lua: the Cave of Wonders Petra-follow trigger stands off the walk boxes, so the walk of the drive to it never
starts; once the drive has tried it, path to its edge on the boxes, and 120 frames after the free walk is still and
nothing new is selectable, use the block in the wall (obj_logicalBlock1, never Game Selectable), as the caves drive of
research/2026-11-04/s2g1 does. ]]
if S2R_P and not rawget(_G, "S2B_CW") then
  S2B_CW = true
  Callback_OnPostUpdate:Add(function()
    if not S2B_CWP and Game_GetMode() == eModeNavigate and S2R_TW and S2R_TW["trigger_dialog_petraFollow"] and AgentExists("trigger_dialog_petraFollow") and AgentGetProperty("trigger_dialog_petraFollow", "Trigger Enabled") then S2B_CWP = GetFrameNumber() S2R_P("PATH petraFollow") PathAgentTo(Game_GetPlayer(), Vector(-1.48, 3, 65.0)) end
    if S2B_CWP and not S2B_CWB and AgentExists("obj_logicalBlock1") and Game_GetMode() == eModeNavigate and not Navigate_IsPathing() and not AgentGetProperty("trigger_dialog_petraFollow", "Trigger Enabled") then
      S2B_CWS = S2B_CWS or GetFrameNumber()
      if GetFrameNumber() >= S2B_CWS + 120 then S2B_CWB = true S2R_P("USE block") ThreadStart(function() Navigate_PathToAndUseAgent(AgentFind("obj_logicalBlock1")) end) end
    else S2B_CWS = nil end
  end)
end
