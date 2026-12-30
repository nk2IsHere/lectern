-- The player's side and the enemies' side of a free fight of Season One. The mod's own code moves Jesse, the camera and
-- the enemies (FreeCombat, packages/mcsm_combat_mod). The game's scripts keep the mode of the fight, the weapon, the
-- health and the deaths. Their line, along which Jesse goes, and their thread of each frame do not start.
-- The first episode has another script for its player than the later ones. The script of the mod for each of them gives
-- its names in the table `game`:
--   enabled   the function that begins and ends a fight
--   attack    the function of the buttons for a swing
--   path      the function that gives an enemy its way
--   quiet     the functions of the other keys
--   hurt      the property with the chore of a hit on Jesse
--   weapon    a function that gives the weapon and its picture to Jesse as a fight begins
--   sword     a function that returns the agent of the weapon
--   points    a function that returns the harm of the weapon
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local options = Mod.Require("options.lua")

local kEnabled = "Combat Player - Enabled"
local kEnemyEnabled = "Combat Enemy - Enabled"
local kHealth = "Health - Current"
local kDamageDialog = "Combat Enemy - Damage Dialog"
local kDeathDialog = "Combat Enemy - Death Dialog"
local kStartTime = "Chored Movement - Start Time"
local kWalkAnimator = "Walk Animator - Enabled"
local kInputMap = "Combat.imap"
local kReticle = "ui_reticle.scene"
local kLight = "Render EnvLight Group"

-- The kinds of enemies with values, by the functions with which the game starts them.
local kCreeper, kSkeleton = "CreeperSpawn", "SkeletonSpawn"
local kKinds = { "ZombieSpawn", kCreeper, kSkeleton }

-- The game's icon of the weapon with the button of its swing, as Season Two has them. The game's thread hides and shows
-- the others.
local kIcons = "ui_combat.scene"
local kIcon, kMouse = "ui_combat_weaponIcon", "ui_combat_weaponSwapMouse"
local kOthers = {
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

local function nothing()
end

local function hide(name, on)
  if AgentExists(name) and AgentIsHidden(name) ~= on then
    AgentHide(name, on)
  end
end

return function(game)
  -- The player of the free fight that runs, and what takes its copies of enemies and its things away.
  local mine, leave
  local things, fights = {}, 0

  -- Makes what the place gives to Jesse beside the sword, such as a shield, and what a blast shows. The mod's code holds
  -- and moves it. A thing takes the light of the sword. Those of the last fight can still be there, thus each fight has names of its own.
  local make = guard(function(player)
    local names, meshes, textures = FreeCombat.Things()
    local sword = game.sword(player)
    local light = sword and sword.mProps[kLight]
    fights = fights + 1
    for i, name in ipairs(names) do
      local own = "freeCombat_" .. fights .. name .. i
      -- A thing without a mesh is a light, and one with a set of properties in its place is an effect.
      local isLight, isEffect = meshes[i] == "", string.find(meshes[i], "%.prop$")
      if (isLight or ResourceExists(meshes[i])) and not AgentExists(own) then
        local prop = isLight and "light.prop" or isEffect and meshes[i] or "module_renderable.prop"
        local thing = AgentCreate(own, prop, nil, nil, AgentGetScene(player), false, true)
        if not isLight and not isEffect then
          AgentSetProperty(thing, "D3D Mesh", meshes[i])
          if textures[i] ~= "" then
            ShaderOverrideAllTextures(thing, textures[i] .. ".d3dtx")
          end
        end
        if light and not isEffect then
          AgentSetProperty(thing, kLight, light)
        end
        if name == "shield" or name == "bow" then
          AgentAttachToNode(thing, player, "wrist_L")
        end
        table.insert(things, thing)
        FreeCombat.Thing(name, thing)
      end
    end
  end)

  -- The game holds the frame at each death, with its smoke and at each new enemy, which hides a cut of its own camera. A
  -- camera that the player turns would stand still with it. This is the time until which the frame goes on.
  local flows = -1
  local kSmoke = 0.7
  local goesOn = guard(function()
    return GetTotalTime() <= flows
  end)
  local hold = RenderDelay
  _G.RenderDelay = function(...)
    if not goesOn() then
      return hold(...)
    end
  end

  -- Every enemy comes through here as it begins to fight and as it dies.
  local join = guard(function(agent, on)
    local props = agent.mProps
    if not FreeCombat.Foe(agent, on, true, agent.freeCombatMore == true, agent.freeCombatKind) then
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

  local function frame()
    hide(kIcon, false)
    -- The button that the icon shows for a pad jumps in a free fight.
    hide(kMouse, not Input_UseCursor())
    for _, name in ipairs(kOthers) do
      hide(name, true)
    end
  end

  local begin = guard(function()
    local player = Game_GetPlayer()
    -- The line of the scene before has Jesse on a thing of its own.
    if AgentGetParent(player) then
      AgentDetach(player)
    end
    if ChoredMovement_IsActive() then
      ChoredMovement_Stop()
    end
    local rail = player.mProps["Chored Movement - Chore Forward"]
    rail = rail and ResourceGetName(rail) or ""
    -- The game puts Jesse to a time of the line or leaves him at his place.
    local starts = PropertyIsLocal(AgentGetRuntimeProperties(player), kStartTime)
    if not FreeCombat.Begin(player, options(), rail, starts) then
      return false
    end
    mine = player
    player.mProps[kWalkAnimator] = false
    SceneHide(kReticle, true)
    InputMapperActivate(kInputMap, true)
    -- The free walk of the game is on under its fights and would move Jesse too.
    Navigate_SetEventOverrides(nothing)
    DirectControl_SetJoystickDirection(kVecZero)
    -- The weapon comes into Jesse's hand by the game's own chore, and its icon needs the scene.
    ThreadStart(function()
      SceneAdd(kIcons)
      Yield()
      if mine == player then
        game.weapon(player)
        make(player)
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

  local finish = guard(function()
    local player = mine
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
    Navigate_SetEventOverrides()
    SceneHide(kReticle, false)
    PropertyRemove(AgentGetRuntimeProperties(player), kStartTime)
    ThreadStart(SceneRemove, kIcons)
  end)

  local enabled = _G[game.enabled]
  _G[game.enabled] = function(on, ...)
    if on and not mine then
      if begin() then
        return
      end
    elseif mine and not on then
      return finish()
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

  -- The function of a kind runs as one of its enemies starts to fight.
  for _, kind in ipairs(kKinds) do
    local spawn = _G[kind]
    if spawn then
      _G[kind] = function(name, ...)
        if mine then
          local enemy = AgentFind(name)
          join(enemy, true)
          if enemy.freeCombatMore then
            flows = math.max(flows, GetTotalTime())
          end
          -- The game's own creeper goes off by a thread of its own, and its skeleton stands in the way of its scenes.
          if kind ~= "ZombieSpawn" and enemy.freeCombat then
            return
          end
        end
        return spawn(name, ...)
      end
    end
  end

  -- The enemies' own way and attacks.
  local path = _G[game.path]
  _G[game.path] = function(enemy, ...)
    -- The thread of a zombie looks for a way once more after its end, and the game makes a thing for a new one then.
    if enemy.freeCombat ~= true and enemy.freeCombatCopy ~= true then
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

  -- The death of an enemy. The game goes on with the story by a dialog of the enemy, which shows the last blow as a scene.
  -- Where the mod has a goal, the enemy goes up in smoke, and the mod counts the dead.
  -- A blast throws the body first, by the clip of the death from the second in which it leaves the ground.
  local kThrown, kLeaves, kRate, kLies = "skM1_action_zombieHitAndDies.anm", 0.36, 0.8, 0.65
  local function flies(enemy)
    local body = PlayAnimation(enemy, kThrown, 9999)
    ControllerSetTime(body, kLeaves)
    ControllerSetTimeScale(body, kRate)
    Sleep(kLies)
    if AgentIsValid(enemy) then
      flows = GetTotalTime() + kSmoke
      Combat_DoDeath(enemy)
      Sleep(0.6)
    end
    if AgentIsValid(enemy) then
      AgentHide(enemy, true)
    end
    enemy.freeCombatThrown = nil
    ControllerKill(body)
  end

  local function dies(enemy, thrown)
    local props = enemy.mProps
    props[kHealth] = 0
    if thrown and FreeCombat.Goal() > 0 then
      props[kDeathDialog] = ""
      enemy.freeCombatDied, enemy.freeCombatThrown = GetTotalTime(), true
      join(enemy, false)
      ThreadStart(flies, enemy)
      return
    end
    if FreeCombat.Goal() == 0 then
      ThreadStart(Combat_DoDeath, enemy)
      return
    end
    local dialog = props[kDeathDialog]
    props[kDeathDialog] = ""
    flows = GetTotalTime() + kSmoke
    Combat_DoDeath(enemy)
    props[kDeathDialog] = dialog
    enemy.freeCombatDied = GetTotalTime()
    join(enemy, false)
  end

  -- Plays the clip of a hit on an enemy. One that the hit does not stop keeps its steps.
  local function reel(enemy, stops)
    local name = AgentGetName(enemy)
    FreeCombat.Flinch(enemy, ChorePlay("skM1_action_zombieHitReactNoMover.chore", 70, "default", name), not stops)
  end

  -- A hit of the sword. The blade of the mod's code found the enemy, and the game takes the health and plays the death.
  FreeCombat.OnHit(guard(function(enemy, harm, swing, stops, _, thrown)
    local props = enemy.mProps
    if not mine or props[kHealth] <= 0 then
      return
    end
    local left = props[kHealth] - FreeCombat.Points(game.points(mine)) * harm
    if left <= 0.001 then
      Health_DoDamageSplash(enemy)
      return dies(enemy, thrown)
    end
    props[kHealth] = left
    local scene = props[kDamageDialog]
    if scene ~= "" then
      -- A hit that the story shows.
      props[kDamageDialog] = ""
      ThreadStart(Game_RunDialog, scene, true)
      return
    end
    Health_DoDamageSplash(enemy)
    reel(enemy, stops)
  end))

  -- A creeper went off. Its blast is the mod's.
  FreeCombat.OnBurst(guard(function(enemy)
    local props = enemy.mProps
    props[kHealth] = 0
    props[kEnemyEnabled] = false
    AgentHide(enemy, true)
    enemy.freeCombatDied = GetTotalTime()
    join(enemy, false)
  end))

  -- An enemy that stands open after a parry or a dodge.
  FreeCombat.OnOpen(guard(function(enemy)
    reel(enemy, true)
  end))

  -- More enemies than the scene has. One that is dead and whose smoke is gone comes again from another place. While all
  -- of them live it is a copy of one, which leaves with the end of the fight. A guest is of a kind that has no part in the
  -- game's fight. It is always a copy, as chores of the scene hold the others.
  local copies, count = {}, 0
  local function free(kind, guest, own)
    local from
    for _, enemy in ipairs(Combat_GetAllEnemies(false)) do
      local props, copy = enemy.mProps, enemy.freeCombatCopy
      if props["Combat Enemy - Spawn Function"] == kind and (guest or enemy.freeCombat or enemy.freeCombatDied) then
        from = from or not copy and enemy or nil
        -- One of a kind of the mod's own comes again as this kind alone.
        local died = (copy or not guest) and enemy.freeCombatKind == own and enemy.freeCombatDied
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
      copy.freeCombatCopy, copy.freeCombatKind = true, own
      copy.mProps[kDeathDialog] = ""
      -- The skeleton of the game has no death of its own in a fight.
      copy.mProps["Combat Enemy - Death Function"] = "ZombieDeath"
      table.insert(copies, copy)
    end
    return copy
  end

  -- The armour of an enemy is a copy of Jesse that shows some meshes alone, in the pose of the enemy. Not every episode has
  -- all of them in Jesse's model. One that it lacks, such as the helmet, is a thing on the head.
  local kMeshes, kShares = "D3D Mesh List", "Render Share Skeleton With Agent"
  local function dress(enemy, own)
    local shows, texture = FreeCombat.Suit(own)
    if not shows then
      return
    end
    local suits = enemy.freeCombatSuit
    if not suits then
      count = count + 1
      local suit = AgentDuplicate("freeCombat_suit_" .. count, mine, false, false, false, true)
      suits = { suit }
      enemy.freeCombatSuit = suits
      table.insert(things, suit)
      local wanted = {}
      for _, name in ipairs(shows) do
        wanted[string.lower(name)] = true
      end
      for _, mesh in ipairs(ContainerToTable(mine.mProps[kMeshes])) do
        local name = string.gsub(ResourceGetName(mesh), "%.d3dmesh$", "")
        local low = string.lower(name)
        AgentSetProperty(suit, "Mesh " .. name .. " - Visible", wanted[low] == true)
        wanted[low] = nil
      end
      ShaderOverrideAllTextures(suit, texture .. ".d3dtx")
      suit.mProps[kWalkAnimator] = false
      AgentSetProperty(suit, kShares, AgentGetName(enemy))
      AgentAttach(suit, enemy)
      AgentSetPos(suit, kVecZero)
      AgentSetRot(suit, kVecZero)
      for _, name in ipairs(shows) do
        local mesh = name .. ".d3dmesh"
        if wanted[string.lower(name)] and ResourceExists(mesh) then
          local own = "freeCombat_suit_" .. count .. "_" .. #suits
          local part = AgentCreate(own, "module_renderable.prop", nil, nil, AgentGetScene(enemy), false, true)
          AgentSetProperty(part, "D3D Mesh", mesh)
          ShaderOverrideAllTextures(part, texture .. ".d3dtx")
          AgentAttachToNode(part, enemy, "head")
          table.insert(things, part)
          table.insert(suits, part)
        end
      end
    end
    FreeCombat.Wears(enemy, unpack(suits))
  end

  -- An archer gets a bow and an arrow at the wrists. The mod's code shows, moves and shoots them.
  local function arm(enemy)
    local bow, arrow = FreeCombat.Bow(enemy)
    if not bow then
      return
    end
    local both = enemy.freeCombatBow
    if not both then
      local name = AgentGetName(enemy)
      both = {}
      for i, wrist in ipairs({ "wrist_L", "wrist_R" }) do
        local thing = AgentCreate(name .. "_thing" .. i, i == 1 and bow or arrow, nil, nil, AgentGetScene(enemy), false, true)
        AgentAttachToNode(thing, enemy, wrist)
        table.insert(things, thing)
        both[i] = thing
      end
      enemy.freeCombatBow = both
      -- The stand below the steps of the mod. The things of the scene have no part in it.
      local none = "__skip"
      local stand = ChorePlay("skM1_idle_skeletonHoldBow.chore", -600, "Skeleton", name, "obj_bowA", none, "obj_arrowA", none)
      ControllerSetLooping(stand, true)
    end
    FreeCombat.Bow(enemy, both[1], both[2])
  end

  -- A thing on the head by which one knows an enemy. The mod's code moves it.
  local function crown(enemy)
    local mesh = FreeCombat.Hat(enemy)
    if not mesh or not ResourceExists(mesh) then
      return
    end
    local hat = enemy.freeCombatHat
    if not hat then
      hat = AgentCreate(AgentGetName(enemy) .. "_hat", "module_renderable.prop", nil, nil, AgentGetScene(enemy), false, true)
      AgentSetProperty(hat, "D3D Mesh", mesh)
      table.insert(things, hat)
      enemy.freeCombatHat = hat
    end
    FreeCombat.Hat(enemy, hat)
  end

  FreeCombat.OnMore(guard(function(kind, x, y, z, health, own)
    own = own ~= "" and own or nil
    local enemy = mine and free(kind, health > 0, own)
    if not enemy then
      return
    end
    enemy.freeCombatDied = nil
    enemy.freeCombatMore = true
    AgentSetWorldPos(enemy, Vector(x, y, z))
    AgentFacePos(enemy, AgentGetWorldPos(mine))
    enemy.mProps[kHealth] = health > 0 and health or 3
    AgentHide(enemy, false)
    enemy.mProps[kEnemyEnabled] = true
    if own or kind == kSkeleton then
      -- The game starts the enemy in a thread of its own.
      ThreadStart(function()
        WaitForNextFrame()
        if mine and enemy.freeCombat then
          dress(enemy, own)
          arm(enemy)
          crown(enemy)
        end
      end)
    end
  end))
  leave = guard(function()
    local gone, held = copies, things
    copies, things = {}, {}
    for _, thing in ipairs(held) do
      if AgentIsValid(thing) then
        AgentHide(thing, true)
      end
    end
    for _, enemy in ipairs(Combat_GetAllEnemies(false)) do
      enemy.freeCombatMore, enemy.freeCombatDied = nil, nil
    end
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
      for _, thing in ipairs(held) do
        if AgentIsValid(thing) then
          AgentDestroy(thing)
        end
      end
    end)
  end)

  -- The goal of the mod is reached, and the story goes on by the dialog of the last death. Where the game has a scene for
  -- each death, the runs of the dialog for the others pass first. They show nothing without the enemy that they are for.
  FreeCombat.OnClear(guard(function()
    local _, dialog, passes = FreeCombat.Goal()
    local player = mine
    if not player or dialog == "" then
      return
    end
    player.mProps["Combat Player - Active Target"] = ""
    ThreadStart(function()
      for _ = 1, passes do
        flows = GetTotalTime()
        Game_RunDialog(dialog, true)
      end
      Game_RunDialog(dialog, false)
    end)
  end))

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
    FreeCombat.Upper(ChorePlay(player.mProps[game.hurt], 9850))
  end))

  -- The keys and the pad of the fight are read by the mod's code, in each frame. The attack comes with the game's own
  -- buttons for it.
  -- The key E builds. On a pad the first button jumps, the second one dodges, the third one builds and the left trigger
  -- raises the shield. These are their codes, as not every episode has the names of all.
  local function isOther(code)
    return code == 69 or code == 512 or code == 513 or code == 514 or code == 520
  end
  local primary = _G[game.attack]
  _G[game.attack] = function(event, ...)
    if not mine then
      return primary(event, ...)
    end
    -- Some buttons come again as they go up.
    if not Game_IsPaused() and not isOther(event and event.code) and (not event or Input_IsBegin(event)) then
      FreeCombat.Swing()
    end
  end
  for _, name in ipairs(game.quiet) do
    local own = _G[name]
    if own then
      _G[name] = function(...)
        if not mine then
          return own(...)
        end
      end
    end
  end
end
