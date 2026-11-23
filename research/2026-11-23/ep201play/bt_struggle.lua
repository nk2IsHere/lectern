--[[ Beacon Town: the pagoda’s struggle unhurried. After a material pile’s use, cs_pagodaBuild runs
StruggleQTE_Enter, whose struggle mode starts about 30 frames after the station shows again, the frame the drive’s
station step would use the next agent (a use then, a dialog, keeps the struggle from ever starting); the exe takes
either side of that race from run to run. So after a pile’s use the station step is held (its timer restarted each
frame) until the struggle shows, or for 300 frames. ]]
if S2R_P and not rawget(_G, "S2B_SQ") then
  S2B_SQ = true
  Callback_OnPostUpdate:Add(function()
    local f = GetFrameNumber()
    if not S2B_SQF then
      for _, n in ipairs({"obj_logicalStoneBeaconTown", "obj_logicalWoodBeaconTown", "obj_logicalWoolPink"}) do
        if S2R_VU and (S2R_VU[n] or 0) > 0 then S2B_SQF = f S2R_P("HOLD for the struggle") end
      end
      return
    end
    if S2B_SQD then return end
    if Game_GetMode() == eModeStruggle or f > S2B_SQF + 300 then S2B_SQD = true S2R_P("HOLD done") return end
    if Game_GetMode() == eModeStation then S2CW_ST = f end
  end)
end
