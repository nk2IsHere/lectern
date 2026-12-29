-- The free fights of the episodes from the second one on, whose player has a list of weapons (s1/fight.lua).
local PrismUI, Mod = ...

-- Without the code of the mod, as in a tool that does not have it, the fights stay as they are.
if not FreeCombat then
  return
end

local kPoints = "Weapon - Melee Damage Infliction"

local function sword(player)
  local name = (ContainerToTable(player.mProps["Combat Player - Weapon Agents"]) or {})[1]
  return name and AgentFind(name)
end

Mod.Require("s1/fight.lua")({
  enabled = "CombatPlayer_Enabled",
  attack = "CombatPlayer_AttackPrimary",
  path = "CombatPlayer_GetEnemyPathPos",
  quiet = {
    "CombatPlayer_MoveForward",
    "CombatPlayer_MoveReverse",
    "CombatPlayer_MoveLeft",
    "CombatPlayer_MoveRight",
    "CombatPlayer_OnLeftStick",
    "CombatPlayer_AttackRelease",
    "CombatPlayer_SwitchWeapon",
    "CombatPlayer_RetargetClosestEnemy",
  },
  hurt = "Combat Player - Hit Reaction Chore",
  weapon = function(player)
    initializeWeapons(player)
  end,
  sword = sword,
  points = function(player)
    local weapon = sword(player)
    return weapon and AgentGetProperty(weapon, kPoints) or 1
  end,
})
