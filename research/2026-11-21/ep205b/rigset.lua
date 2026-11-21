--[[ rigset.lua: logs each AgentSetRot on a light rig (CharLightComposer_UpdateRig sets the rig yaw) with the frame,
     the rig, the yaw and the camera, so the frames the light composer turns a rig can be compared. ]]
if rawget(_G, "S2B_RS") == nil and rawget(_G, "AgentSetRot") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_RS = AgentSetRot
  AgentSetRot = function(a, v, ...)
    local ok, n = pcall(AgentGetName, a)
    if ok and n and string.find(n, "lightrig_", 1, true) == 1 and v and type(v) ~= "number" then
      local cam = rawget(_G, "SceneGetCamera") and Game_GetScene and SceneGetCamera(Game_GetScene())
      S2R_P("RIGSET " .. GetFrameNumber() .. " " .. n .. string.format(" yaw=%.1f", v.y) .. " cam=" .. tostring(cam and AgentGetName(cam)))
    end
    return S2B_RS(a, v, ...)
  end
end
