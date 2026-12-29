-- The free fights of the first episode, whose player has one weapon and a script of its own (s1/fight.lua).
local PrismUI, Mod = ...

if not FreeCombat then
  return
end

Mod.Require("s1/fight.lua")({
  enabled = "CombatJesseEnabled",
  attack = "Combat_PlayerAttackPrimary",
  path = "CombatJesseGetEnemyPathPos",
  quiet = {
    "Combat_PlayerMoveForward",
    "Combat_PlayerMoveReverse",
    "Combat_PlayerMoveLeft",
    "Combat_PlayerMoveRight",
    "Combat_OnLeftStick",
    "Combat_OnSwipeLeft",
    "Combat_OnSwipeRight",
  },
  hurt = "Combat Jesse - Hit Reaction Chore",
  weapon = function(player)
    if AgentExists("ui_combat_weaponIcon") then
      ShaderOverrideAllTextures("ui_combat_weaponIcon", player.mProps["Combat Jesse - Weapon UI Texture"])
    end
  end,
  sword = function(player)
    local name = player.mProps["Combat Player - Hurt Box Agent"]
    return AgentExists(name) and AgentFind(name)
  end,
  points = function(player)
    return player.mProps["Combat Player - Damage Infliction"]
  end,
})

-- The game's own function of a zombie's death takes the name of the zombie for the zombie and ends there, as a scene of the
-- game is over it. Its chore has the smoke, with the clip of a creeper and without an end for the body. The later episodes
-- have a clip of their own for a zombie, with these times.
local death = ZombieDeath
_G.ZombieDeath = function(name)
  if not FreeCombat.Active() then
    return death(name)
  end
  PathAgentStop(name)
  -- A body that a blast threw lies already.
  if AgentFind(name).freeCombatThrown then
    ChorePlayOnAgent("skM1_action_zombieDies.chore", name, 9998)
    return
  end
  ControllerSetTime(PlayAnimation(name, "skM1_action_zombieHitAndDies.anm", 9999), 0.4)
  Sleep(0.55)
  ChorePlayOnAgent("skM1_action_zombieDies.chore", name, 9998)
  Sleep(0.5)
  AgentHide(name, true)
end
