--[[ peek_right.lua: at a peek with a Right chore the drive looks Right first (it tries Up, Down, Left, Right in
turn from S2R_PN and selects the first it finds): the big choice of Xara Town then takes the Fred folk. ]]
if S2R_P and not rawget(_G, "S2B_PK") then
  S2B_PK = true
  Callback_OnPostUpdate:Add(function() if Game_GetMode() == eModePeek and (S2R_PN or 0) < 3 and not S2R_PS and AgentGetProperty("logic_peek", "Peek - Chore Right") then S2R_PN = 3 end end)
end
