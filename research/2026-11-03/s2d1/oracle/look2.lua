-- S2d oracle helpers, loaded after research/2026-11-02/s2h1/oracle/s2h.lua (needs S2H).
-- L2.prefs(): the render prefs by name. L2.envLights(scene): every agent with an EnvLight type and its
-- EnvLight keys. L2.scaleEnv(scene, f): multiplies every EnvLight's intensity by f (f = 0 turns the
-- real-time environment lights off, leaving lightmaps, emissive and ambient); L2.restoreEnv() undoes it.
L2 = {}
L2.prefNames = { "Render Quality", "Texture Quality", "Render - HBAO Platform Preset", "Render - HBAO Deinterleaving Type",
  "Render - DOF Quality", "Render - Bokeh Quality", "Render - Bokeh Occlusion Type", "Render - Glow Quality",
  "Debug - Override GPU Quality", "FX anti-aliasing", "Enable Subtitles" }
function L2.prefs()
  local p = GetPreferences()
  local out = {}
  for _, k in ipairs(L2.prefNames) do
    local ok, v = pcall(PropertyGet, p, k)
    out[k] = ok and tostring(v) or "?"
  end
  return out
end
function L2.envLights(scene)
  local out = {}
  for _, a in pairs(SceneGetAgents(scene) or {}) do
    local p = AgentGetProperties(a)
    if PropertyExists(p, "EnvLight - Type") then
      out[#out + 1] = { name = AgentGetName(a), hidden = AgentIsHidden(a), keys = S2H.get(a, S2H.lightKeys) }
    end
  end
  return out
end
L2.saved = {}
function L2.scaleEnv(scene, f)
  local n = 0
  for _, a in pairs(SceneGetAgents(scene) or {}) do
    local p = AgentGetProperties(a)
    if PropertyExists(p, "EnvLight - Intensity") then
      local name = AgentGetName(a)
      if L2.saved[name] == nil then L2.saved[name] = PropertyGet(p, "EnvLight - Intensity") end
      PropertySet(p, "EnvLight - Intensity", L2.saved[name] * f)
      n = n + 1
    end
  end
  return n
end
function L2.restoreEnv()
  for name, v in pairs(L2.saved) do
    PropertySet(AgentGetProperties(name), "EnvLight - Intensity", v)
  end
  L2.saved = {}
  return true
end
