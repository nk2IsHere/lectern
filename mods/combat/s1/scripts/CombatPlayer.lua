-- The player's side of a free fight of this season. The mod's own code moves Jesse and the camera (FreeCombat,
-- packages/mcsm_combat_mod). The game's scripts keep the mode of the fight, the weapon, the health and the deaths. Its
-- line, along which Jesse goes, and its thread of each frame do not start.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- Without the code of the mod, as in a tool that does not have it, the fights stay as they are.
if not FreeCombat then
  return
end

local kEnabled = "Combat Player - Enabled"
local kEnemyEnabled = "Combat Enemy - Enabled"
local kHealth = "Health - Current"
local kDeathDialog = "Combat Enemy - Death Dialog"
local kWalkAnimator = "Walk Animator - Enabled"
local kInputMap = "Combat.imap"
local kReticle = "ui_reticle.scene"

-- The player of the free fight that runs, and what takes its copies of enemies away.
local mine, leave

-- Every enemy comes through here as it begins to fight and as it dies.
local join = guard(function(agent, on)
  local props = agent.mProps
  if not FreeCombat.Foe(agent, on, true, false) then
    if agent.freeCombat then
      agent.freeCombat = nil
      props[kWalkAnimator] = true
    end
    return
  end
  agent.freeCombat = true
  -- The steps have clips of their own. The game looks for a way of its own else.
  props[kWalkAnimator] = false
  PathAgentStop(agent)
end)

-- The game's icon of the weapon with the button of its swing, as Season Two has them. The game's thread hides and shows
-- the others.
local kIcons = "ui_combat.scene"
local kIcon, kMouse = "ui_combat_weaponIcon", "ui_combat_weaponSwapMouse"
local others = {
  "ui_combat_arrowLeft",
  "ui_combat_arrowRight",
  "ui_combat_weaponIcon2",
  "ui_combat_weaponSwapArrows",
  "ui_combat_weaponSwapController",
  "ui_combat_weaponSwapController2",
  "ui_combat_weaponSwapMouse2",
  "ui_combat_weaponSwapTouch",
  "ui_combat_weaponSwapTouch2",
}
local function hide(name, on)
  if AgentExists(name) and AgentIsHidden(name) ~= on then
    AgentHide(name, on)
  end
end
local function frame()
  hide(kIcon, false)
  -- The button that the icon shows for a pad jumps in a free fight.
  hide(kMouse, not Input_UseCursor())
  for _, name in ipairs(others) do
    hide(name, true)
  end
end

local begin = guard(function(player)
  -- The line of the scene before has Jesse on a thing of its own.
  if AgentGetParent(player) then
    AgentDetach(player)
  end
  if ChoredMovement_IsActive() then
    ChoredMovement_Stop()
  end
  if not FreeCombat.Begin(player, Mod.Option("difficulty"), Mod.Option("signs")) then
    return false
  end
  mine = player
  player.mProps[kWalkAnimator] = false
  SceneHide(kReticle, true)
  InputMapperActivate(kInputMap, true)
  -- The weapon comes into Jesse's hand by the game's own chore, and its icon needs the scene.
  ThreadStart(function()
    SceneAdd(kIcons)
    Yield()
    if mine == player then
      initializeWeapons(player)
    end
  end)
  for _, enemy in ipairs(Combat_GetAllEnemies(true)) do
    join(enemy, true)
  end
  local each = guard(frame)
  ThreadStart(function()
    while mine == player do
      if not Game_IsPaused() then
        each()
      end
      Yield()
    end
  end)
  return true
end)

local finish = guard(function(player)
  mine = nil
  FreeCombat.End()
  leave()
  for _, enemy in ipairs(Combat_GetAllEnemies(false)) do
    if enemy.freeCombat then
      enemy.freeCombat = nil
      enemy.mProps[kWalkAnimator] = true
    end
  end
  player.mProps[kWalkAnimator] = true
  InputMapperActivate(kInputMap, false)
  SceneHide(kReticle, false)
  PropertyRemove(AgentGetRuntimeProperties(player), "Chored Movement - Start Time")
  ThreadStart(SceneRemove, kIcons)
end)

local enabled = CombatPlayer_Enabled
_G.CombatPlayer_Enabled = function(on, ...)
  local player = Game_GetPlayer()
  if on and not mine then
    if begin(player) then
      return
    end
  elseif mine and not on then
    return finish(player)
  end
  return enabled(on, ...)
end

-- A lost fight begins again at the last checkpoint, which can be minutes ago. The line that leads to the fight gets one
-- as it starts. By then the game has not changed anything for the fight.
local saves = guard(function(agent)
  agent = agent or Game_GetPlayer()
  local node = AgentGetProperty(agent, "Chored Movement - Dialog End")
  if FreeCombat.Saves(agent, node) then
    Checkpoint(node)
  end
end)
local start = ChoredMovement_Start
_G.ChoredMovement_Start = function(agent, ...)
  saves(agent)
  return start(agent, ...)
end

-- The game runs the function of a kind of enemies as one of them starts to fight.
local run = Combat_RunFunction
_G.Combat_RunFunction = function(func, agent, ...)
  run(func, agent, ...)
  if mine and agent ~= mine and func == agent.mProps["Combat Enemy - Spawn Function"] then
    join(agent, true)
  end
end

-- The enemies' own way and attacks.
local path = CombatPlayer_GetEnemyPathPos
_G.CombatPlayer_GetEnemyPathPos = function(enemy, ...)
  if not enemy.freeCombat then
    return path(enemy, ...)
  end
end
local attack = ZombieAttack
if attack then
  _G.ZombieAttack = function(name, ...)
    if not mine or not AgentFind(name).freeCombat then
      return attack(name, ...)
    end
  end
end

-- The bodies and the arms of the game's own test. The mod tests the way of the arm.
local eval = EvalHit
_G.EvalHit = function(...)
  if not mine then
    return eval(...)
  end
end

-- A hit of the sword. The blade of the mod's code found the enemy, and the game takes the health and plays the death.
FreeCombat.OnHit(guard(function(enemy, harm, swing, stops)
  local weapon = mine and AgentFind((ContainerToTable(mine.mProps["Combat Player - Weapon Agents"]) or {})[1])
  if not weapon then
    return
  end
  local props = enemy.mProps
  local damage = FreeCombat.Points(AgentGetProperty(weapon, "Weapon - Melee Damage Infliction") or 1)
  local left = props[kHealth] - damage * harm
  Health_DoDamageSplash(enemy)
  if left > 0.001 then
    props[kHealth] = left
    local name = AgentGetName(enemy)
    -- One that goes on keeps its steps.
    FreeCombat.Flinch(enemy, ChorePlay("skM1_action_zombieHitReactNoMover.chore", 70, "default", name), not stops)
    return
  end
  -- The mod's goal counts the dead. The dialogs of the game's groups would end the fight or let others fall.
  local dialog = props[kDeathDialog]
  props[kDeathDialog] = ""
  props[kHealth] = 0
  Combat_DoDeath(enemy)
  props[kDeathDialog] = dialog
  enemy.freeCombatDied = GetTotalTime()
  join(enemy, false)
end))

-- More enemies than the scene has. One that is dead and whose smoke is gone comes again from another place. While all of
-- them live it is a copy of one, which leaves with the end of the fight.
local copies, count = {}, 0
local function free(kind)
  local from
  for _, enemy in ipairs(Combat_GetAllEnemies(false)) do
    local props = enemy.mProps
    if props["Combat Enemy - Spawn Function"] == kind and (enemy.freeCombat or enemy.freeCombatDied) then
      from = from or not enemy.freeCombatCopy and enemy or nil
      local died = enemy.freeCombatDied
      if died and not props[kEnemyEnabled] and GetTotalTime() - died > 2 then
        return enemy
      end
    end
  end
  if not from then
    return
  end
  -- With a name that is new in the session, as the engine keeps the properties of a name.
  local name
  repeat
    count = count + 1
    name = "freeCombat_" .. AgentGetName(from) .. "_" .. count
  until not AgentExists(name) and not AgentExists(name .. "_hurtBox")
  local copy = AgentDuplicate(name, from, false, false, true, true)
  if copy then
    copy.freeCombatCopy = true
    copy.mProps[kDeathDialog] = ""
    table.insert(copies, copy)
  end
  return copy
end
FreeCombat.OnMore(guard(function(kind, x, y, z)
  local enemy = mine and free(kind)
  if not enemy then
    return
  end
  enemy.freeCombatDied = nil
  AgentSetWorldPos(enemy, Vector(x, y, z))
  AgentFacePos(enemy, AgentGetWorldPos(mine))
  enemy.mProps[kHealth] = 3
  AgentHide(enemy, false)
  enemy.mProps[kEnemyEnabled] = true
end))
leave = guard(function()
  local gone = copies
  copies = {}
  for _, agent in ipairs(gone) do
    if AgentIsValid(agent) then
      agent.mProps[kEnemyEnabled] = false
      AgentHide(agent, true)
    end
  end
  -- The game's threads of a fighter still use it for a moment.
  ThreadStart(function()
    Sleep(3)
    for _, agent in ipairs(gone) do
      if AgentIsValid(agent) then
        for _, child in pairs(AgentGetAttachments(agent)) do
          AgentDestroy(child)
        end
        AgentDestroy(agent)
      end
    end
  end)
end)

-- The blow of an enemy got to Jesse.
FreeCombat.OnReach(guard(function(enemy)
  local player = mine
  if not player or not FreeCombat.Struck(enemy) then
    return
  end
  if not PropertyGet(GetPreferences(), "Enable God Mode") then
    local harm = enemy.mProps["Combat Enemy - Damage Infliction"] * FreeCombat.Harm(enemy)
    local left = player.mProps[kHealth] - harm
    player.mProps[kHealth] = math.max(0, left)
    if left <= 0 then
      local lost = FreeCombat.Lost()
      player.mProps[kEnabled] = false
      if lost ~= "" then
        ThreadStart(Game_RunDialog, lost, false)
      end
      return
    end
  end
  FreeCombat.Upper(ChorePlay(player.mProps["Combat Player - Hit Reaction Chore"], 9850))
end))

-- The keys and the pad of the fight are read by the mod's code, in each frame. The attack comes with the game's own
-- buttons for it.
local primary = CombatPlayer_AttackPrimary
_G.CombatPlayer_AttackPrimary = function(event, ...)
  if not mine then
    return primary(event, ...)
  end
  -- The first button of a pad jumps, and its left trigger raises the shield.
  local code = event and event.code
  if not Game_IsPaused() and code ~= kEventCodeButtonA and code ~= 520 then
    FreeCombat.Swing()
  end
end

for _, name in ipairs({
  "CombatPlayer_MoveForward",
  "CombatPlayer_MoveReverse",
  "CombatPlayer_MoveLeft",
  "CombatPlayer_MoveRight",
  "CombatPlayer_OnLeftStick",
  "CombatPlayer_AttackRelease",
  "CombatPlayer_SwitchWeapon",
  "CombatPlayer_RetargetClosestEnemy",
}) do
  local own = _G[name]
  if own then
    _G[name] = function(...)
      if not mine then
        return own(...)
      end
    end
  end
end
