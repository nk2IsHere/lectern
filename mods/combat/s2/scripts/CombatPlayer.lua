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

local begin = guard(function(player)
  if FreeCombat.Begin(player) then
    player.mProps[kStamina] = false
  end
end)

local begun = guard(function(player)
  if FreeCombat.Active() then
    -- The steps have clips of their own.
    player.mProps[kWalkAnimator] = false
  end
end)

local finish = guard(function(player)
  if FreeCombat.Active() then
    FreeCombat.End()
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

-- The keys and the pad of the fight are read by the mod's code, in each frame.
for _, name in ipairs({
  "CombatPlayer_MoveForward",
  "CombatPlayer_MoveReverse",
  "CombatPlayer_MoveLeft",
  "CombatPlayer_MoveRight",
  "CombatPlayer_TargetLeft",
  "CombatPlayer_TargetRight",
  "CombatPlayer_OnLeftStick",
  "CombatPlayer_OnRightStick",
  "CombatPlayer_AttackPrimary",
  "CombatPlayer_AttackRelease",
}) do
  local own = _G[name]
  _G[name] = function(...)
    if not FreeCombat.Active() then
      return own(...)
    end
  end
end
