local keys = {"material_skM1_jesse201_eyes_skM1_jesse201_skinA_M - Diffuse Texture", "material_skM1_jesse201_eyes_skM1_jesse201_eyesGlow_M - Diffuse Texture", "material_skM1_jesse201_eyelids_skM1_jesse201_skinA_M - Diffuse Texture", "material_skM1_jesse201_head_skM1_jesse201_skinA_M - Diffuse Texture"}
local o = {}
for _, k in ipairs(keys) do o[k] = tostring(AgentHasProperty("Jesse", k)) end
local rig = "templateRig_charLightComposer"
o.rig = tostring(AgentExists(rig)) .. " character=[" .. tostring(AgentExists(rig) and AgentGetProperty(rig, "CharLightComposer - Character")) .. "]"
return o
