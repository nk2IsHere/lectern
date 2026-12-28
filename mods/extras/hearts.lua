-- The hearts of the game's fights, shown where the game has none. The values are in the transient properties of Jesse.
-- They count above those of the game there, and a save does not keep them.
local PrismUI, Mod = ...

local player, enabled, current = "Jesse", "Health - Enabled", "Health - Current"
local hearts = {}

-- True while the game itself shows its hearts.
function hearts.own()
  return PropertyGet(AgentGetRuntimeProperties(player), enabled) == true
end

-- Shows the hearts, as many as `left` or as many as the game counts.
function hearts.show(left)
  local props = AgentGetTransientProperties(player)
  if left then PropertySet(props, current, left) end
  if not PropertyIsLocal(props, enabled) then
    Health_ShowDuringCutscenes(true)
    PropertySet(props, enabled, true)
  end
end

-- Shows as many hearts as the game counts from now on.
function hearts.refill()
  local props = AgentGetTransientProperties(player)
  if PropertyIsLocal(props, current) then PropertyRemove(props, current) end
end

-- Gives the hearts back to the game, which hides them where it has none.
function hearts.release()
  local props = AgentGetTransientProperties(player)
  for _, key in ipairs{ enabled, current } do
    if PropertyIsLocal(props, key) then PropertyRemove(props, key) end
  end
end

return hearts
