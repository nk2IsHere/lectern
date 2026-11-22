-- Makes agents from props in Jesse's scene, plays a clip alone on each (paused at a time) and reads
-- bones' local rotations (the parent's world rotation inverted times the bone's) through a helper
-- agent attached to each bone in turn; run through joints_oracle.sh.
A3 = {}
function A3.make(name, prop, i)
  local sc = AgentGetScene("Jesse")
  local cam = SceneGetCamera(sc)
  local p, f = AgentGetWorldPos(cam), AgentGetForwardVec(cam)
  if not AgentExists(name) then AgentCreate(name, prop, Vector(0, 0, 0), Vector(0, 0, 0), sc) end
  AgentSetWorldPos(name, Vector(p.x + 3 * f.x + (i - 2) * 1.2, p.y + 3 * f.y - 1, p.z + 3 * f.z))
  if not AgentExists("a3_probe") then
    AgentCreate("a3_probe", "dummy.prop", Vector(0, 0, 0), Vector(0, 0, 0), sc)
  end
  return tostring(AgentExists(name))
end
function A3.play(name, clip, t)
  for _, c in pairs(AgentGetControllers(name) or {}) do ControllerKill(c) end
  AgentSetProperty(name, "Walk Animator - Enabled", false)
  AgentEnableMover(name, false)
  local c = PlayAnimation(name, clip)
  ControllerSetPriority(c, 20000)
  ControllerPause(c)
  ControllerSetTime(c, t)
  A3[name] = c
  return "ok"
end
local function qmul(a, b)
  return {a[4]*b[1] + a[1]*b[4] + a[2]*b[3] - a[3]*b[2], a[4]*b[2] - a[1]*b[3] + a[2]*b[4] + a[3]*b[1],
    a[4]*b[3] + a[1]*b[2] - a[2]*b[1] + a[3]*b[4], a[4]*b[4] - a[1]*b[1] - a[2]*b[2] - a[3]*b[3]}
end
local function world(name, bone)
  AgentAttachToNode("a3_probe", name, bone)
  AgentSetPos("a3_probe", Vector(0, 0, 0))
  AgentSetRot("a3_probe", Vector(0, 0, 0))
  local r = AgentGetWorldRotQuat("a3_probe")
  return {r.x, r.y, r.z, r.w}
end
-- pairs: {{bone, parent}, …}; the local rotation's angle in degrees and its quaternion.
function A3.read(name, pairs_)
  for _, c in pairs(AgentGetControllers(name) or {}) do
    if c ~= A3[name] then ControllerKill(c) end
  end
  local out = {}
  for _, p in ipairs(pairs_) do
    local w, pw = world(name, p[1]), world(name, p[2])
    local l = qmul({-pw[1], -pw[2], -pw[3], pw[4]}, w)
    local ang = 2 * math.deg(math.acos(math.min(1, math.abs(l[4]))))
    out[#out + 1] = string.format("%s %.2f (%.4f,%.4f,%.4f,%.4f)", p[1], ang, l[1], l[2], l[3], l[4])
  end
  return name .. " t " .. string.format("%.3f", ControllerGetTime(A3[name])) .. ": " .. table.concat(out, "; ")
end
return "loaded"
