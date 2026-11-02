-- s2h1 oracle helpers (loaded into Minecraft2.exe's Lua through the S2 harness: `lua "$(cat s2h.lua)"`).
-- S2H.props(agent, pat): property keys of an agent matching a Lua pattern, with plain values.
-- S2H.lights(scene): agents with light/Enlighten keys and those values.
S2H = {}
local function val(v)
  local t = type(v)
  if t == "number" or t == "boolean" or t == "string" then return v end
  if t == "table" then
    if v.r ~= nil then return { r = v.r, g = v.g, b = v.b, a = v.a } end
    if v.x ~= nil then return { x = v.x, y = v.y, z = v.z, w = v.w } end
    local ok, n = pcall(AgentGetName, v)
    if ok and n then return "agent:" .. n end
    local ok2, rn = pcall(ResourceGetName, v)
    if ok2 and rn then return "res:" .. rn end
    return "table"
  end
  if v == nil then return nil end
  local ok, rn = pcall(ResourceGetName, v)
  if ok and rn then return "res:" .. rn end
  return tostring(v)
end
function S2H.props(a, pat)
  local p = AgentGetProperties(a)
  local out = {}
  for _, k in pairs(PropertyGetKeys(p) or {}) do
    local ks = tostring(k)
    if not pat or string.find(ks, pat) then out[ks] = val(PropertyGet(p, k)) end
  end
  return out
end
function S2H.lights(scene, pat)
  pat = pat or "[Ll]ight"
  local out = {}
  for _, a in pairs(SceneGetAgents(scene) or {}) do
    local n = AgentGetName(a)
    local p = AgentGetProperties(a)
    local hit = false
    for _, k in pairs(PropertyGetKeys(p) or {}) do
      local ks = tostring(k)
      if string.find(ks, pat) then hit = true break end
    end
    if hit then
      local pos = AgentGetWorldPos(a)
      out[#out + 1] = { name = n, pos = val(pos), hidden = AgentIsHidden(a), props = S2H.props(a, pat) }
    end
  end
  return out
end
-- Known key names (the release build's keys are hashed symbols, so names are asked for directly).
S2H.lightKeys = { "EnvLight - Type", "EnvLight - Enabled", "EnvLight - Mobility", "EnvLight - Color", "EnvLight - Intensity",
  "EnvLight - Intensity Diffuse", "EnvLight - Intensity Dimmer", "EnvLight - Intensity Specular", "EnvLight - Enlighten Intensity",
  "EnvLight - Enlighten Bake Behavior", "EnvLight - Radius", "EnvLight - Distance Falloff", "EnvLight - Spot Angle Inner",
  "EnvLight - Spot Angle Outer", "EnvLight - Shadow Type", "EnvLight - Groups", "EnvLight - Enabled Group", "EnvLight - Wrap",
  "EnvLight - Opacity", "EnvLight - LOD Behavior", "EnvLight - Bake Allowed on Static", "EnvLight - Priority",
  "EnvLightGroup - Enlighten Intensity", "EnvLightGroup - Enabled", "EnvLightGroup - Groups",
  "CinRig - Enlighten Intensity", "CinRig - Enlighten Saturation", "CinRig - Intensity EnvLight", "CinRig - Intensity CinLight" }
function S2H.get(a, keys)
  local p = AgentGetProperties(a)
  local out = {}
  for _, k in ipairs(keys) do
    if PropertyExists(p, k) then out[k] = val(PropertyGet(p, k)) end
  end
  return out
end
function S2H.lights2(scene)
  local out = {}
  for _, a in pairs(SceneGetAgents(scene) or {}) do
    local r = S2H.get(a, S2H.lightKeys)
    if next(r) then
      out[#out + 1] = { name = AgentGetName(a), pos = val(AgentGetWorldPos(a)), rot = val(AgentGetWorldRot(a)), hidden = AgentIsHidden(a), props = r }
    end
  end
  return out
end
return "s2h loaded 2"
