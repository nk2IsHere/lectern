-- The option Headset Sounds. The stand in Harper's lab starts as Jesse puts the headset on, and only the headset itself
-- is heard. The episode has sounds of the stand's machinery that no scene plays. A heavy one starts the stand here, and
-- a light one comes each time its lamps go on.
local PrismUI, Mod = ...
local scenes = Mod.Require("scenes.lua")

local folder = "/107/107 SFX/07_labMesaInterior/Headset/"
-- The seconds of the scene. The lamps go on in one shot, and again in the next one.
local sounds = {
  { 4.75, "sfx_headset_piston_hvy_swtnr_01" },
  { 6.0, "sfx_headset_piston_lite_swtnr_01" },
  { 6.61, "sfx_headset_piston_lite_swtnr_03" },
}

scenes.starts({ ["env_labMesaInterior_use_pressurePlate_3.chore"] = sounds }, "headset_sounds", function(id, chore)
  for _, sound in ipairs(sounds) do
    if not scenes.reach(id, chore, sound[1]) then return end
    SoundPlayEventByName(folder .. sound[2])
  end
end)

Mod.Require("torch_line.lua")
