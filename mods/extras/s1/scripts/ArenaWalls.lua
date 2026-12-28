-- The option More Hearts. In the walls battle the game hides Jesse's hearts at the respawn and shows them
-- again two minutes later, as the next fight starts.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local hearts = Mod.Require("hearts.lua")

-- The scenes with which the two parts of the battle without hearts start. A Continue starts with one of them too.
local pit, plan = "env_arenaWalls_battle_cs_respawnPit_1.chore", "env_arenaWalls_battle_amb_attackOldBuilders_1.chore"
local inside, shown = false, false

-- The time in the pit until the hearts fill again.
local empty = 1

local fill = guard(hearts.refill)
local function refill()
  Sleep(empty)
  fill()
end

local update = guard(function()
  local show = inside and Mod.Option("more_hearts")
  if show == shown then return end
  shown = show
  if not show then
    hearts.release()
  elseif inside == pit then
    hearts.show(0)
    ThreadStart(refill)
  else
    hearts.show()
  end
end)

Callback_DialogOnExchangeBegin:Add(guard(function(dialog, node)
  local chore = DlgExchangeGetChore(dialog, node)
  local name = chore and ResourceGetName(chore)
  if name == pit or name == plan then
    inside = name
    -- The game hides the hearts in the same frame, before it plays the scene.
    update()
  end
end))

Mod.EveryTick(guard(function()
  if inside and hearts.own() then inside = false end
  update()
end))

Mod.Require("fake_death.lua")
