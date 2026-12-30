-- The player's side of a free fight. The mod's own code moves Jesse and the camera (FreeCombat, packages/mcsm_combat_mod).
-- The game's script keeps the start and the end of the fight, the weapon, the health and the death.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local options = Mod.Require("options.lua")

-- Without the code of the mod, as in a tool that does not have it, the fights stay as they are.
if not FreeCombat then
  return
end

local kWalkAnimator = "Walk Animator - Enabled"
local kUseStamina = "Combat Player - Use Stamina"
local kStamina = "Combat Player - Current Stamina"
local kStaminaBack = "Combat Player - Stamina Recharge Rate"
local kTired = "Combat Player - Is Exhausted"
local kDamage = "Weapon - Damage"
local kKnockback = "Weapon - Knockback Distance"
local kHitSound = "Weapon - Hit SFx Chore"
local kDamagedChores = "Combat Character - Damaged Chores"

local begin = guard(function(player)
  if FreeCombat.Begin(player, options()) then
    -- The game's bar shows the stamina of the mod, which comes back by the mod's rules.
    player.mProps[kUseStamina] = true
    player.mProps[kStaminaBack] = 0
  end
end)

-- Makes the shield, the bow and the arrows, which the mod's code holds and moves. A thing takes the light of the sword.
-- Those of the last fight can still be there, thus each fight has names of its own.
local kGroup = "Render EnvLight Group"
local fights = 0
local function make(player)
  local names, meshes = FreeCombat.Things()
  repeat
    fights = fights + 1
  until not names[1] or not AgentExists("freeCombat_" .. fights .. names[1] .. 1)
  local weapon = player.currentWeapon
  for i, name in ipairs(names) do
    if ResourceExists(meshes[i]) then
      local thing = AgentCreate("freeCombat_" .. fights .. name .. i, "obj_arrowA201.prop", nil, nil, AgentGetScene(player), false, true)
      AgentSetProperty(thing, "D3D Mesh", meshes[i])
      if weapon and weapon.mProps[kGroup] then
        AgentSetProperty(thing, kGroup, weapon.mProps[kGroup])
      end
      if name == "shield" or name == "bow" then
        AgentAttachToNode(thing, player, "wrist_L")
      end
      FreeCombat.Keep(thing)
      FreeCombat.Thing(name, thing)
    end
  end
end

local icon
local begun = guard(function(player)
  if FreeCombat.Active() then
    make(player)
    icon(player)
    -- The steps have clips of their own.
    player.mProps[kWalkAnimator] = false
  end
end)

-- The game's icon of the weapon in the hand. A bow has none, and its picture lies on a cell of the inventory then.
-- Lectern's screen draws the item too.
local kIcon, kBow = "ui_combat_weaponIcon", "ui_combat_weaponItem"
local shown
function icon(player)
  if not AgentExists(kIcon) then
    return
  end
  local hand = FreeCombat.Hand()
  local bow = hand == "bow"
  if hand ~= shown then
    if bow and not AgentExists(kBow) then
      local agent = AgentCreate(kBow, "ui_combat_weaponIcon.prop", AgentGetWorldPos(kIcon), nil, "ui_combat.scene", false, true)
      AgentSetProperty(agent, "Render Global Scale", 0.69)
      AgentSetProperty(agent, "Render Layer", 3)
      ShaderOverrideAllTextures(agent, "ui_icon_bow.d3dtx")
      FreeCombat.Keep(agent)
    end
    if bow then
      ShaderOverrideAllTextures(AgentFind(kIcon), "ui_inventory_cell.d3dtx")
    elseif shown and player.currentWeapon then
      ShaderOverrideAllTextures(AgentFind(kIcon), player.currentWeapon:GetUITexture())
    end
    shown = hand
  end
  if AgentExists(kBow) and AgentIsHidden(kBow) == bow then
    AgentHide(kBow, not bow)
  end
  -- The game's picture beside it has the mouse button of the sword. The button that it shows for a pad jumps in a free fight.
  AgentHide(kIcon, false)
  AgentHide("ui_combat_weaponSwapMouse", bow or not Input_UseCursor())
  AgentHide("ui_combat_weaponSwapController", true)
end

-- Gives the game's bar the stamina of the mod, with the part of the last use that goes out of it.
local had, empty
local function stamina(player)
  local props = player.mProps
  local now, tired = props[kStamina], props[kTired]
  if had and now < had then
    props[kStamina] = had
    CombatPlayer_DrainStamina(had - now)
    props[kStamina] = now
  end
  had = now
  if tired then
    -- The game gives a tired Jesse other poses as this changes. The mod has its own.
    props[kTired] = now <= 0
    CombatPlayer_UpdateStamina(player)
    props[kTired] = true
  else
    CombatPlayer_UpdateStamina(player)
  end
  if tired and not empty then
    empty = ChorePlay("ui_combat_staminaBarEmpty")
    ControllerSetLooping(empty, true)
  elseif empty and not tired then
    ControllerKill(empty)
    empty = nil
  end
end

local finish = guard(function(player)
  if FreeCombat.Active() then
    FreeCombat.End()
    FreeCombat.Leave()
    PropertyRemove(player.mProps, kUseStamina)
    PropertyRemove(player.mProps, kStaminaBack)
    if empty then
      ControllerKill(empty)
    end
    shown, had, empty = nil, nil, nil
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
  icon(player)
  stamina(player)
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

-- Plays the clip of a hit on an enemy. One that the hit does not stop keeps its attack and its steps.
local function reel(enemy, swing, stops)
  local weapon = enemy.currentWeapon
  if stops and weapon then
    weapon:KillAnim()
  end
  local chores = ContainerToTable(enemy.mProps[kDamagedChores])
  local chore = chores and (chores[swing] or chores[1])
  if chore then
    local controller = ChorePlay(chore, 70, "default", AgentGetName(enemy), "defaultWeapon", AgentGetName(weapon))
    FreeCombat.Flinch(enemy, controller, not stops)
  end
end

-- A hit of the sword. The blade of the mod's code found the enemy, and the game takes the health and plays the death.
FreeCombat.OnHit(guard(function(enemy, harm, swing, stops, quiet)
  local player = Game_GetPlayer()
  local weapon = player.currentWeapon
  if not weapon then
    return
  end
  local props = weapon.mProps
  local damage, way, hit = props[kDamage], props[kKnockback], props[kHitSound]
  props[kDamage], props[kKnockback] = damage * harm, 0
  if quiet then
    props[kHitSound] = ""
  end
  weapon.attackIndex = swing
  weapon:HitTarget(player, enemy)
  -- The push of the hit is the mod's.
  PhysicsStopMovingAgent(enemy)
  props[kDamage], props[kKnockback], props[kHitSound] = damage, way, hit
  if enemy.mProps["Health - Current"] <= 0 then
    return
  end
  reel(enemy, swing, stops)
end))

-- An enemy that stands open after a parry or a dodge.
FreeCombat.OnOpen(guard(function(enemy)
  reel(enemy, 1, true)
end))

-- A hit on Jesse. The game takes the health, and the push and the time without harm are the mod's.
local hurt = guard(function(player, weapon)
  -- An arrow slows Jesse with a cloud of frost, which would cover the enemies for half a second.
  if player.slownessController then
    ControllerSetTimeScale(player.slownessController, 3)
  end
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
-- buttons for it. On a pad the first one jumps, the second one dodges, the third one builds and the left trigger raises
-- the shield.
local function isOther(code)
  return code == kEventCodeButtonA or code == kEventCodeButtonB or code == kEventCodeButtonX or code == kEventCodeTriggerL
end
local attack = CombatPlayer_AttackPrimary
_G.CombatPlayer_AttackPrimary = function(event, ...)
  if not FreeCombat.Active() then
    return attack(event, ...)
  end
  if not Game_IsPaused() and not isOther(event and event.code) then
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
  "CombatPlayer_SwitchWeapon",
}) do
  local own = _G[name]
  _G[name] = function(...)
    if not FreeCombat.Active() then
      return own(...)
    end
  end
end
