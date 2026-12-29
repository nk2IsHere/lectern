-- The enemies' side of a free fight. The mod's code moves them and gives them their turns, and the game's scripts keep
-- their attacks, their clips and their deaths.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

-- Every fighter comes through here, as the kinds of enemies call it for their own start and end.
local joins = guard(function(agent, on)
  if FreeCombat.Foe(agent, on == true) then
    -- The steps have clips of their own.
    agent.mProps["Walk Animator - Enabled"] = false
  end
end)
local enabled = CombatCharacter_Enabled
_G.CombatCharacter_Enabled = function(agent, on, ...)
  enabled(agent, on, ...)
  joins(agent, on)
end

local move = CombatCharacter_UpdateMovement
_G.CombatCharacter_UpdateMovement = function(...)
  if not FreeCombat.Active() then
    return move(...)
  end
end

local mayAttack = guard(FreeCombat.MayAttack)
local attacks = guard(function(agent)
  local weapon = agent.currentWeapon
  FreeCombat.Attacks(agent, weapon and weapon.mController)
end)
local attack = CombatCharacter_Attack
_G.CombatCharacter_Attack = function(agent, ...)
  if not FreeCombat.Active() then
    return attack(agent, ...)
  end
  if mayAttack(agent) then
    attack(agent, ...)
    attacks(agent)
  end
end
