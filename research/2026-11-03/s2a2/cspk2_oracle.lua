-- Plays S2 clips alone on Jesse in Minecraft2.exe and reads his bones'
-- world transforms through a helper agent attached to each bone in turn
-- (an attach moves the helper's node at once); run through the S2 harness
-- by cspk2_oracle.sh.
S2A2 = {}
S2A2.bones = {"root","pelvis","leg_L","knee_L","ankle_L","heel_L","leg_R",
  "knee_R","ankle_R","heel_R","spine1","spine2","spine3","spine4",
  "shoulder_L","arm_L","elbow_L","wrist_L","shoulder_R","arm_R","elbow_R",
  "wrist_R","neck","neck2","head","brow_L","brow_R","eyelidUpper_L",
  "eyelidUpper_R","eyepivot_L","eye_L","eyepivot_R","eye_R","eyelidLower_L",
  "jaw","eyelidLower_R"}
-- Jesse's walk animator and the clip's mover are turned off, and he is put
-- three metres in front of the camera: the exe updates the skeleton's nodes
-- only while the agent is in view, so off screen they read stale.
function S2A2.place()
  local cam = SceneGetCamera(AgentGetScene("Jesse"))
  local p, f = AgentGetWorldPos(cam), AgentGetForwardVec(cam)
  AgentSetWorldPos("Jesse", Vector(p.x + 3 * f.x, p.y + 3 * f.y - 1, p.z + 3 * f.z))
end
function S2A2.play(body, face, mirrored)
  for _, c in pairs(AgentGetControllers("Jesse") or {}) do ControllerKill(c) end
  AgentSetProperty("Jesse", "Walk Animator - Enabled", false)
  AgentEnableMover("Jesse", false)
  S2A2.place()
  S2A2.cb = PlayAnimation("Jesse", body)
  S2A2.cf = face and PlayAnimation("Jesse", face) or nil
  for _, c in ipairs({S2A2.cb, S2A2.cf}) do
    ControllerSetPriority(c, 20000)
    ControllerPause(c)
  end
  if mirrored then ControllerSetMirrored(S2A2.cb, true) end
  if not AgentExists("s2a2_probe") then
    AgentCreate("s2a2_probe", "dummy.prop", Vector(0, 0, 0), Vector(0, 0, 0),
      AgentGetScene("Jesse"))
  end
  return "ok"
end
-- Kills every other controller on Jesse (a running dialog keeps adding
-- chores), puts him in view again (the cutscene's camera cuts), then sets the
-- clips' times.
function S2A2.set(tb, tf)
  for _, c in pairs(AgentGetControllers("Jesse") or {}) do
    if c ~= S2A2.cb and c ~= S2A2.cf then ControllerKill(c) end
  end
  S2A2.place()
  ControllerSetTime(S2A2.cb, tb)
  if S2A2.cf then ControllerSetTime(S2A2.cf, tf) end
  return "ok"
end
local function v3(v) return string.format("[%.9g,%.9g,%.9g]", v.x, v.y, v.z) end
function S2A2.read()
  local q = AgentGetWorldRotQuat("Jesse")
  local n = {}
  for _, b in ipairs(S2A2.bones) do
    AgentAttachToNode("s2a2_probe", "Jesse", b)
    AgentSetPos("s2a2_probe", Vector(0, 0, 0))
    AgentSetRot("s2a2_probe", Vector(0, 0, 0))
    local v, r = AgentGetWorldPos("s2a2_probe"), AgentGetWorldRotQuat("s2a2_probe")
    table.insert(n, string.format('"%s":[%.9g,%.9g,%.9g,%.9g,%.9g,%.9g,%.9g]',
      b, v.x, v.y, v.z, r.x, r.y, r.z, r.w))
  end
  local cs = {}
  for _, c in pairs(AgentGetControllers("Jesse") or {}) do
    table.insert(cs, string.format('[%s,%.9g,%.9g]', tostring(c == S2A2.cb or c == S2A2.cf),
      ControllerGetPriority(c), ControllerGetContribution(c)))
  end
  return string.format(
    '{"agent":%s,"quat":[%.9g,%.9g,%.9g,%.9g],"tb":%.9g,"tf":%.9g,"nodes":{%s},"controllers":[%s]}',
    v3(AgentGetWorldPos("Jesse")), q.x, q.y, q.z, q.w,
    ControllerGetTime(S2A2.cb), S2A2.cf and ControllerGetTime(S2A2.cf) or -1,
    table.concat(n, ","), table.concat(cs, ","))
end
return "loaded"
