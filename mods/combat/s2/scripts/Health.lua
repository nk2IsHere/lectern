-- The game colours a character red for three quarters of a second after a hit. In a free fight Jesse's head fills a part of
-- the frame, and the mod's code colours Jesse half as much and shorter.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

local own = guard(function(agent)
  return FreeCombat.Active() and agent == Game_GetPlayer()
end)

local splash = Health_DoDamageSplash
_G.Health_DoDamageSplash = function(agent, ...)
  if not own(agent) then
    splash(agent, ...)
  end
end
