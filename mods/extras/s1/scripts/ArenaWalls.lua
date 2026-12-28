-- The option Hearts After the Respawn. In the walls battle the game hides Jesse's hearts at the respawn and shows them
-- again two minutes later, as the next fight starts.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local hearts = Mod.Require("hearts.lua")

-- The game writes a checkpoint at the start of the two parts without hearts, and a Continue runs that again.
local pit, plan = "cs_respawnPit", "amb_attackOldBuilders"
local inside, shown = false, false

-- The time in the pit until the hearts fill again.
local empty = 1

local fill = guard(hearts.refill)
local function refill()
  Sleep(empty)
  fill()
end

local update = guard(function()
  local show = inside and Mod.Option("respawn_hearts")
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

local checkpoint = Checkpoint
_G.Checkpoint = function(node, ...)
  if node == pit or node == plan then
    inside = node
    -- The game hides the hearts later in this frame.
    update()
  end
  return checkpoint(node, ...)
end

Mod.EveryTick(guard(function()
  if inside and hearts.own() then inside = false end
  update()
end))
