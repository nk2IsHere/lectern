--[[ center_climb.lua: the sea temple centre’s first visit climbs its four flights and walks into the artifact talk at
the top, which the drive’s own trigger walks never reach (each flight’s foot stands just off its level’s walk boxes,
and the drive walks the triggers by name, the talk first, from below). Once the drive has talked to Jack, on each
level (by Jesse’s height) the walk goes to the walk boxes’ point nearest the next flight’s foot, 0.1 m inside (the
top level: into the artifact talk), then the stick is held toward the foot through the camera as DirectControl maps
it until a cutscene takes over; the drive’s exploring and trigger walks are held meanwhile. After the talk the
structure S2C_WANT is picked before any other agent until it hides (built), then the hold ends. ]]
if S2R_P and not rawget(_G, "S2C_ON") then
  S2C_ON = true
  S2C_LV = {{6.0, -7.358, -302.295, -8.74, -302.33}, {12.0, -21.53, -308.563, -21.51, -309.53}, {15.0, -11.706, -338.974, -11.44, -339.0}, {18.01, 9.556, -339.024, 10.39, -339.04}, {20.96, 19.61, -316.6, 19.61, -316.6}}
  S2C_HOLD = true
  S2C_TRIG0 = S2R_TRIG
  S2R_TRIG = function() if S2C_HOLD and ScriptManagerGetCurrentScriptName() == "SeaTempleInteriorCenter.lua" then return nil end return S2C_TRIG0() end
  S2C_PICK0 = S2R_PICK
  S2R_PICK = function()
    local w = rawget(_G, "S2C_WANT") local a = w and S2C_DONE and S2C_HOLD and AgentFind(w)
    if a and AgentGetProperty(a, "Game Selectable") and not AgentIsHidden(a) then return a, (S2R_USED[w] or 0) end
    return S2C_PICK0()
  end
  Callback_OnPostUpdate:Add(function()
    if ScriptManagerGetCurrentScriptName() ~= "SeaTempleInteriorCenter.lua" or not S2C_HOLD then return end
    local f = GetFrameNumber()
    if S2C_DONE then
      local a = AgentFind(rawget(_G, "S2C_WANT") or "") if S2C_WSEEN and a and AgentIsHidden(a) then S2C_HOLD = false S2R_P("STRUCTURE built") end
      if a and not AgentIsHidden(a) then S2C_WSEEN = true end
      return
    end
    if not (S2R_USED and S2R_USED["Jack"]) then return end
    local j = Game_GetPlayer() if not j then return end
    local nav = Game_GetMode() == eModeNavigate and not Game_ModeIsOnStack(eModeCutscene)
    if not S2C_GO then if not nav or Navigate_IsPathing() then return end S2C_GO = f S2R_EXPLORE = false S2R_P("CLIMB start") end
    local p = AgentGetWorldPos(j) local lv = 1
    for i, l in ipairs(S2C_LV) do if p.y > l[1] - 1 then lv = i end end
    if lv ~= S2C_LVL then S2C_LVL = lv S2C_PL = nil end
    if not nav then
      if S2C_ST then S2C_ST = nil DirectControl_SetJoystickDirection(Vector(0, 0, 0)) end
      S2C_PL = nil if S2C_AT5 then S2C_TALK = true end
      return
    end
    if S2C_TALK then S2C_DONE = true S2R_EXPLORE = true S2R_P("CLIMB done") return end
    local l = S2C_LV[lv]
    if not S2C_PL then S2C_PL = f if lv == 5 then S2C_AT5 = true end S2R_P("CLIMB " .. lv) PathAgentTo(j, Vector(l[2], l[1], l[3])) return end
    if Navigate_IsPathing() then return end
    if f > S2C_PL + 600 then S2C_PL = nil return end
    local cam = AgentGetCamera(j) if not cam then return end
    local dx, dz = l[4] - p.x, l[5] - p.z local d = math.sqrt(dx * dx + dz * dz)
    if d < 0.05 then DirectControl_SetJoystickDirection(Vector(0, 0, 0)) return end
    dx, dz = dx / d, dz / d
    local r = AgentGetRightVec(cam, true) local fw = AgentGetForwardVec(cam, true)
    local det = r.x * fw.z - r.z * fw.x if math.abs(det) < 1e-6 then return end
    local sx = (dx * fw.z - dz * fw.x) / det local sy = (r.x * dz - r.z * dx) / det local sl = math.sqrt(sx * sx + sy * sy)
    S2C_ST = true DirectControl_SetJoystickDirection(Vector(sx / sl, sy / sl, 0))
  end)
end
