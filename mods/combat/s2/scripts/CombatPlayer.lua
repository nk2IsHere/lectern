-- The player's side of a free fight. The mod's own code moves Jesse and the camera (FreeCombat, packages/mcsm_combat_mod).
-- The game's script keeps the start and the end of the fight, the weapon, the health and the death.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- Without the code of the mod, as in a tool that does not have it, the fights stay as they are.
if not FreeCombat then
  return
end

local kWalkAnimator = "Walk Animator - Enabled"
local kStamina = "Combat Player - Use Stamina"
local kDamage = "Weapon - Damage"
local kKnockback = "Weapon - Knockback Distance"
local kHitSound = "Weapon - Hit SFx Chore"
local kDamagedChores = "Combat Character - Damaged Chores"

local begin = guard(function(player)
  if FreeCombat.Begin(player, Mod.Option("difficulty")) then
    player.mProps[kStamina] = false
  end
end)

local begun = guard(function(player)
  if FreeCombat.Active() then
    -- The steps have clips of their own, and the hearts a screen of their own.
    player.mProps[kWalkAnimator] = false
    player.mProps["Health - Enabled"] = false
  end
end)

local finish = guard(function(player)
  if FreeCombat.Active() then
    FreeCombat.End()
    FreeCombat.Leave()
    PropertyRemove(player.mProps, kStamina)
  end
end)

local enabled = CombatPlayer_Enabled
_G.CombatPlayer_Enabled = function(player, on, ...)
  if on then
    begin(player)
    enabled(player, on, ...)
    begun(player)
  else
    finish(player)
    enabled(player, on, ...)
  end
end

-- What the game's own loop does for the fight in each frame, without the steps.
local function frame(player)
  local anchor = AgentFind("obj_" .. AgentGetName(player) .. "_combatAnchor")
  AgentSetWorldPos(anchor, AgentGetWorldPos(player))
  AgentSetWorldRot(anchor, AgentGetWorldRot(player))
  -- The game's own signs of the weapon. The mod's screen has them.
  for _, name in ipairs({ "ui_combat_weaponIcon", "ui_combat_weaponSwapMouse", "ui_combat_weaponSwapController" }) do
    if AgentExists(name) and not AgentIsHidden(name) then
      AgentHide(name, true)
    end
  end
end

local update = CombatPlayer_Update
_G.CombatPlayer_Update = function(player, ...)
  if not FreeCombat.Active() then
    return update(player, ...)
  end
  local each = guard(frame)
  ThreadStart(function()
    while FreeCombat.Active() do
      if not Game_IsPaused() then
        each(player)
      end
      Yield()
    end
  end)
end

-- A hit of the sword. The blade of the mod's code found the enemy, and the game takes the health and plays the death.
FreeCombat.OnHit(guard(function(enemy, harm, swing, stops, sound)
  local player = Game_GetPlayer()
  local weapon = player.currentWeapon
  if not weapon then
    return
  end
  local props = weapon.mProps
  local damage, way, hit = props[kDamage], props[kKnockback], props[kHitSound]
  props[kDamage], props[kKnockback] = damage * harm, 0
  if sound ~= "" then
    props[kHitSound] = sound
  end
  weapon.attackIndex = swing
  weapon:HitTarget(player, enemy)
  -- The push of the hit is the mod's.
  PhysicsStopMovingAgent(enemy)
  props[kDamage], props[kKnockback], props[kHitSound] = damage, way, hit
  if enemy.mProps["Health - Current"] <= 0 then
    return
  end
  if stops and enemy.currentWeapon then
    enemy.currentWeapon:KillAnim()
  end
  local chores = ContainerToTable(enemy.mProps[kDamagedChores])
  local chore = chores and (chores[swing] or chores[1])
  if chore then
    local controller =
      ChorePlay(chore, 70, "default", AgentGetName(enemy), "defaultWeapon", AgentGetName(enemy.currentWeapon))
    -- One that goes on keeps its steps.
    FreeCombat.Flinch(enemy, controller, not stops)
  end
end))

-- A hit on Jesse. The game takes the health, and the push and the time without harm are the mod's.
local hurt = guard(function(player, weapon)
  if not FreeCombat.Struck(weapon.owner) then
    return
  end
  local props = weapon.mProps
  local damage = props[kDamage]
  props[kDamage] = damage * FreeCombat.Harm(weapon.owner)
  weapon:DealDamage(player)
  props[kDamage] = damage
  local chores = ContainerToTable(player.mProps[kDamagedChores])
  if chores and chores[1] and FreeCombat.Active() then
    local controller =
      ChorePlay(chores[1], 70, "default", AgentGetName(player), "defaultWeapon", AgentGetName(player.currentWeapon))
    FreeCombat.Upper(controller)
  end
end)

local damaged = CombatPlayer_Damaged
_G.CombatPlayer_Damaged = function(player, weapon, ...)
  if not FreeCombat.Active() then
    return damaged(player, weapon, ...)
  end
  -- As in the game, there is no harm after some deaths at one place.
  local easy = Combat_GetNumDeaths() >= AgentGetProperty(player, "Combat Player - Suck Mode Num Deaths")
  if easy or PropertyGet(GetPreferences(), "Enable God Mode") then
    Health_DoDamageSplash(player)
  else
    hurt(player, weapon)
  end
end

-- The keys and the pad of the fight are read by the mod's code, in each frame. The attack comes with the game's own
-- buttons for it.
local attack = CombatPlayer_AttackPrimary
_G.CombatPlayer_AttackPrimary = function(event, ...)
  if not FreeCombat.Active() then
    return attack(event, ...)
  end
  -- The first button of a pad jumps.
  if not Game_IsPaused() and not (event and event.code == kEventCodeButtonA) then
    FreeCombat.Swing()
  end
end

for _, name in ipairs({
  "CombatPlayer_MoveForward",
  "CombatPlayer_MoveReverse",
  "CombatPlayer_MoveLeft",
  "CombatPlayer_MoveRight",
  "CombatPlayer_TargetLeft",
  "CombatPlayer_TargetRight",
  "CombatPlayer_OnLeftStick",
  "CombatPlayer_OnRightStick",
  "CombatPlayer_AttackRelease",
}) do
  local own = _G[name]
  _G[name] = function(...)
    if not FreeCombat.Active() then
      return own(...)
    end
  end
end
