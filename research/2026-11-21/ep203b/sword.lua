--[[ sword.lua: injected with trace.lua: each frame of the spider fight, the world frame (position, forward, right) and box corners 0 and 7 in world space of the sword and each spider, and AgentCollide of the sword with each spider (SW lines). (a block comment: mkdrive.py joins the lines) ]]
if rawget(_G, "S2T_SW") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_P") ~= nil then
  S2T_SW = true
  local function v3(v) if v and v.x then return string.format("%.4f,%.4f,%.4f", v.x, v.y, v.z) end return tostring(v) end
  local function fr(n)
    local a = AgentFind(n)
    local s = n .. " p" .. v3(AgentGetWorldPos(a)) .. " f" .. v3(AgentGetForwardVec(a, true)) .. " r" .. v3(AgentGetRightVec(a, true))
    s = s .. " c0" .. v3(AgentLocalToWorld(a, AgentGetCorner(a, 0))) .. " c7" .. v3(AgentLocalToWorld(a, AgentGetCorner(a, 7)))
    return s
  end
  Callback_OnPostUpdate:Add(function()
    if not AgentExists("Spider01") or not AgentExists("obj_sword_Jesse") or not Game_ModeIsOnStack(eModeCombat) then return end
    local out = "SW " .. GetFrameNumber() .. " | " .. fr("obj_sword_Jesse")
    for _, n in ipairs({"Spider01", "Spider02", "Spider03"}) do
      if AgentExists(n) then out = out .. " | " .. fr(n) .. " hit=" .. tostring(AgentCollide("obj_sword_Jesse", n)) end
    end
    S2R_P(out)
  end)
end
