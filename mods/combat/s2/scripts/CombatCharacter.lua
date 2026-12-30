-- The enemies' side of a free fight. The mod's code moves them and gives them their turns, and the game's scripts keep
-- their attacks, their clips and their deaths.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

if not FreeCombat then
  return
end

local kStops = "Combat Character - Attacks Can Be Interrupted"
local kEnabled = "Combat Character - Enabled"
local kHealth = "Health - Current"
local kDeath = "Combat Character - Death Function"
local kUsualDeath = "CombatCharacter_Death"

local function nothing()
end

-- The game holds the frame at each death and at each fighter that begins, which hides a cut of its own camera. A camera that
-- the player turns would stand still with it. This is the time until which the frame goes on.
local flows = -1
local goesOn = guard(function()
  return FreeCombat.Active() and GetTotalTime() <= flows
end)
local hold = RenderDelay
_G.RenderDelay = function(...)
  if not goesOn() then
    return hold(...)
  end
end

-- Takes a fighter of the story out until its wave comes. The dialog of the fight shows it after this.
local function away(agent)
  ThreadStart(function()
    WaitForNextFrame()
    if AgentIsValid(agent) and FreeCombat.Waits(agent) then
      agent.mProps[kEnabled] = false
      AgentHide(agent, true)
    end
  end)
end

-- The points of health of the fight's values. The dialog of the fight sets those of the story after this.
local function strengthen(agent)
  local health = FreeCombat.Health(agent)
  if health <= 0 then
    return
  end
  agent.mProps[kHealth] = health
  ThreadStart(function()
    WaitForNextFrame()
    if AgentIsValid(agent) and agent.freeCombat and agent.mProps[kHealth] > 0 then
      agent.mProps[kHealth] = health
    end
  end)
end

-- A fight can count the deaths by a function of its own, which ends the fight at a number or brings the dead back after
-- some time. All of these run at the end of the fight, and until then the enemies only die.
local told = {}
local run
local function tells(name, agent, ...)
  local own = agent and agent.freeCombat and not agent.freeCombatMore and name == agent.mProps[kDeath]
  if not own or not name or name == "" or name == kUsualDeath then
    return run(name, agent, ...)
  end
  table.insert(told, { agent = agent, name = name })
  FreeCombat.Told()
  return run(kUsualDeath, agent, ...)
end

-- Every fighter comes through here, as the kinds of enemies call it for their own start and end.
local joins = guard(function(agent, on)
  local props = agent.mProps
  if agent.freeCombat then
    agent.freeCombat = nil
    props[kStops] = agent.freeCombatStops
  end
  if on and FreeCombat.Waits(agent) then
    away(agent)
    return
  end
  local joined, poses =
    FreeCombat.Foe(agent, on == true, props[kStops], agent.freeCombatMore == true, agent.freeCombatKind or "")
  if not joined then
    return
  end
  agent.freeCombat, agent.freeCombatStops = true, props[kStops]
  -- The mod's code has the poses of such an enemy in its attacks and hits, and no chore of the game plays them.
  agent.freeCombatPoses = poses
  -- The file of this function can come after this one.
  if Combat_RunFunction ~= tells then
    run = Combat_RunFunction
    _G.Combat_RunFunction = tells
  end
  strengthen(agent)
  -- The steps have clips of their own, and the mod says which hit stops an attack.
  props["Walk Animator - Enabled"] = false
  props[kStops] = false
  local weapon = agent.currentWeapon
  if weapon and weapon.mProps["Weapon - Type"] == "melee" then
    -- The mod tests the way of the arm.
    weapon.EvalHit = nothing
  elseif weapon and weapon.FireProjectile then
    local fire = weapon.FireProjectile
    weapon.FireProjectile = function(self)
      -- The arrows are the mod's, where a fight has some.
      if not FreeCombat.Shoots(self.owner) then
        return fire(self)
      end
    end
  end
end)
local enabled = CombatCharacter_Enabled
_G.CombatCharacter_Enabled = function(agent, on, ...)
  enabled(agent, on, ...)
  joins(agent, on)
end

local move = CombatCharacter_UpdateMovement
_G.CombatCharacter_UpdateMovement = function(agent, ...)
  if not agent.freeCombat and not FreeCombat.Active() then
    return move(agent, ...)
  end
end

-- The game asks for an attack by the distance. The mod begins it instead.
local attack = CombatCharacter_Attack
_G.CombatCharacter_Attack = function(agent, ...)
  if not agent.freeCombat then
    return attack(agent, ...)
  end
end
FreeCombat.OnAttack(guard(function(agent)
  local weapon = agent.currentWeapon
  if agent.freeCombatPoses then
    FreeCombat.Attacks(agent, nil)
    return
  end
  if weapon then
    weapon:KillAnim()
    -- An attack with a dialog waits for it.
    ThreadStart(attack, agent)
    FreeCombat.Attacks(agent, weapon.mController)
  end
end))

FreeCombat.OnReach(guard(function(agent)
  if agent.currentWeapon then
    agent.currentWeapon:HitTarget(agent, Game_GetPlayer())
  end
end))

-- Enemies beside those of the story. They are copies of its fighters, and the mod's code says when and where they come.
local kWeapons = "Combat Character - Weapon Agents"
local kAfterDeath = "Combat Character - Post Death Dialog"
local more, count = {}, 0
-- The last death that the story counts. It waits until the others are dead.
local held

-- One that has fought comes first, as the others of its kind only walk about in the scene.
local function fighter(kind)
  local other
  for _, agent in ipairs(Combat_GetAllCharacters()) do
    if agent.mProps["Combat Character - Enabled Function"] == kind and not agent.freeCombatMore then
      if agent.currentWeapon then
        return agent
      end
      other = other or agent
    end
  end
  return other
end

-- Gives the copy weapons of its own. Those that a kind makes for itself are left to it.
local function arm(copy, from)
  local own = PropertyGet(AgentGetSceneProperties(copy), kWeapons)
  local names = ContainerToTable(from.mProps[kWeapons]) or {}
  for i, name in ipairs(names) do
    local weapon = AgentExists(name) and AgentFind(name)
    if weapon and weapon.mProps["Weapon - Type"] ~= "melee" then
      local mine = AgentDuplicate(AgentGetName(copy) .. "_weapon" .. i, weapon, true, false, true, true)
      AgentAttachToNode(mine, copy, "wrist_R")
      AgentSetPos(mine, AgentGetPos(weapon))
      AgentSetRot(mine, AgentGetRot(weapon))
      AgentHide(mine, false)
      ContainerClear(own)
      ContainerInsertElement(own, AgentGetName(mine))
    end
  end
end

-- A thing on the head by which one knows an enemy. The mod's code moves it.
local kGroup = "Render EnvLight Group"
local function crown(enemy)
  local mesh = FreeCombat.Hat(enemy)
  if not mesh or not ResourceExists(mesh) then
    return
  end
  local hat = AgentCreate(AgentGetName(enemy) .. "_hat", "obj_arrowA201.prop", nil, nil, AgentGetScene(enemy), false, true)
  AgentSetProperty(hat, "D3D Mesh", mesh)
  if enemy.mProps[kGroup] then
    AgentSetProperty(hat, kGroup, enemy.mProps[kGroup])
  end
  table.insert(more, hat)
  FreeCombat.Hat(enemy, hat)
end

-- Brings the fighter of the story that waited for its wave.
local function back(name, x, y, z)
  local agent = AgentFind(name)
  if not agent then
    return
  end
  AgentSetWorldPos(agent, Vector(x, y, z))
  AgentFacePos(agent, AgentGetWorldPos(Game_GetPlayer()))
  AgentHide(agent, false)
  if agent.mProps[kHealth] <= 0 then
    agent.mProps[kHealth] = 1
  end
  agent.mProps[kEnabled] = true
end

FreeCombat.OnMore(guard(function(kind, x, y, z, health, own)
  -- The game starts the enemy in the next frame.
  flows = GetTotalTime() + 0.1
  if own == "@" then
    back(kind, x, y, z)
    return
  end
  local from = fighter(kind)
  if not from then
    return
  end
  -- With the name of the fighter, as the engine keeps the properties of a name.
  local name
  repeat
    count = count + 1
    name = "freeCombat_" .. AgentGetName(from) .. "_" .. count
  until not AgentExists(name) and not AgentExists(name .. "_hurtBox")
  local copy = AgentDuplicate(name, from, false, false, true, true)
  if not copy then
    return
  end
  copy.freeCombatMore = true
  copy.freeCombatKind = own ~= "" and own or nil
  table.insert(more, copy)
  arm(copy, from)
  local at = Vector(x, y, z)
  AgentSetWorldPos(copy, at)
  AgentFacePos(copy, AgentGetWorldPos(Game_GetPlayer()))
  AgentHide(copy, false)
  copy.mProps[kAfterDeath] = ""
  -- The story counts its own ones alone.
  copy.mProps[kDeath] = kUsualDeath
  if health > 0 then
    copy.mProps[kHealth] = health
  end
  copy.mProps[kEnabled] = true
  if copy.freeCombatKind then
    -- The game starts the enemy in a thread of its own.
    ThreadStart(function()
      WaitForNextFrame()
      if AgentIsValid(copy) and copy.freeCombat then
        crown(copy)
      end
    end)
  end
end))

local waits = guard(function(agent)
  flows = GetTotalTime()
  local dialog = agent.freeCombat and agent.mProps[kAfterDeath]
  if dialog and dialog ~= "" and FreeCombat.Holds(agent) then
    held = { agent = agent, dialog = dialog }
    agent.mProps[kAfterDeath] = ""
  end
end)
local death = CombatCharacter_Death
_G.CombatCharacter_Death = function(agent, ...)
  waits(agent)
  return death(agent, ...)
end

FreeCombat.OnClear(guard(function()
  local all = told
  told = {}
  for _, one in ipairs(all) do
    if AgentIsValid(one.agent) then
      run(one.name, one.agent)
    end
  end
  local last = held
  held = nil
  if last and FreeCombat.Active() then
    last.agent.mProps[kAfterDeath] = last.dialog
    Game_RunDialog(last.dialog, false)
  end
end))

-- An agent that goes with the fight.
FreeCombat.Keep = function(agent)
  table.insert(more, agent)
end

-- The copies leave with the end of the fight.
FreeCombat.Leave = guard(function()
  held, told = nil, {}
  local gone = more
  more = {}
  for _, agent in ipairs(gone) do
    if AgentIsValid(agent) then
      if agent.freeCombatMore and agent.mProps[kEnabled] then
        agent.mProps[kEnabled] = false
      end
      AgentHide(agent, true)
    end
  end
  -- The game's threads of a fighter still use it for a moment.
  ThreadStart(function()
    Sleep(3)
    for _, agent in ipairs(gone) do
      if AgentIsValid(agent) then
        -- With its weapon.
        for _, child in pairs(AgentGetAttachments(agent)) do
          AgentDestroy(child)
        end
        AgentDestroy(agent)
      end
    end
  end)
end)
