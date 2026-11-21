--[[ rigprobe.lua: every 150 frames, for the characters listed, the cinematic light rig they name (Render CinLight
     Rig) and its key light: each agent name, parent, world position and world rotation (as Euler degrees). ]]
if rawget(_G, "S2B_RG") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_RG = 0
  local function desc(a)
    if not a then return "nil" end
    local p = AgentGetWorldPos(a)
    local r = AgentGetWorldRot(a)
    local par = AgentGetParent(a)
    return string.format("%s parent=%s pos=%.2f,%.2f,%.2f rot=%.1f,%.1f,%.1f", tostring(AgentGetName(a)), tostring(par and AgentGetName(par)), p.x, p.y, p.z, r.x, r.y, r.z)
  end
  Callback_OnPostUpdate:Add(function()
    S2B_RG = S2B_RG + 1
    if S2B_RG % 150 ~= 0 then return end
    local upd = nil
    if rawget(_G, "CharLightComposer_SetUpdateEnabled") then
      for i = 1, 20 do
        local un, uv = debug.getupvalue(CharLightComposer_SetUpdateEnabled, i)
        if not un then break end
        if un == "mbUpdateEnabled" then upd = uv end
      end
    end
    local sa = rawget(_G, "Game_GetSceneAgent") and Game_GetSceneAgent()
    S2R_P("COMPOSER " .. GetFrameNumber() .. " update=" .. tostring(upd) .. " blending=" .. tostring(sa and AgentGetProperty(sa, "Scene - Blending Camera")))
    for _, n in ipairs({"Jesse", "Lukas", "Radar"}) do
      if AgentExists(n) then
        local rig = AgentFind(AgentGetProperty(n, "Render CinLight Rig"))
        local key = rig and AgentFind(AgentGetProperty(rig, "CinRig - Light Agent Key"))
        local c = AgentGetWorldRot(n)
        S2R_P("RIG " .. GetFrameNumber() .. " " .. n .. string.format(" rot=%.1f,%.1f,%.1f", c.x, c.y, c.z) .. " | rig " .. desc(rig) .. " | key " .. desc(key))
        local dn = rig and rig.lookAtDummyNode
        local d = dn and AgentFind(dn)
        if d then
          local q = AgentGetWorldRotQuat(d)
          local e = QuaternionGetEuler(q)
          local pn = AgentGetParentNode and AgentGetParentNode(d)
          S2R_P("DUMMY " .. GetFrameNumber() .. " " .. n .. " " .. desc(d) .. " node=" .. tostring(pn) .. string.format(" quat=%.4f,%.4f,%.4f,%.4f yawdeg=%.2f", q.x, q.y, q.z, q.w, math.deg(e.y)) .. " hasHead=" .. tostring(AgentHasNode(AgentFind(n), "Head")))
        else
          S2R_P("DUMMY " .. GetFrameNumber() .. " " .. n .. " none " .. tostring(dn))
        end
      end
    end
  end)
end
