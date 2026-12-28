-- A hit of Jesse's sword on the magma golem of the first stage has the sound and the shake of a hit. The golem takes no
-- harm there and strikes back, and the game leaves the hit itself out (Q-ep204-magma-golem-no-hit-reaction).
local PrismUI, Mod = ...

local damaged = UnderneathRomeoChallenge_Stage1Damaged
_G.UnderneathRomeoChallenge_Stage1Damaged = function(agent, weapon, ...)
  if AgentGetName(weapon.owner) == "Jesse" then
    weapon:PlayHitFx()
  end
  return damaged(agent, weapon, ...)
end
