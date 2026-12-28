-- The bridge of Ellie's courtyard is whole and its windows are in their frames as the storm comes. A save of the first
-- checkpoint in the courtyard holds them where its scene moves them from, 9 and 4 m too low, and a Continue from it
-- brings them back there in the later scene (Q-ep102-bridge-after-continue).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local place = "Scene: Location Info"
local parts = {}
for _, letter in ipairs{ "A", "B", "C", "D" } do
  parts[#parts + 1] = "obj_bridgeEllieCourtyard" .. letter
end
for _, letter in ipairs{ "A", "B", "C", "D", "E", "F", "G", "H" } do
  parts[#parts + 1] = "obj_windowLockdownEllieCourtyard" .. letter
end

local restore = guard(function()
  for _, part in ipairs(parts) do
    if AgentExists(part) then
      -- The place of the save goes, and the part has the one of the scene again.
      PropertyRemove(AgentGetRuntimeProperties(part), place)
    end
  end
end)

-- The game takes this dialog for the storm once its scene is there. Before that the logic of a new part of the episode
-- does not exist yet.
local setDialog = Game_SetSceneDialog
_G.Game_SetSceneDialog = function(dialog, ...)
  if dialog == "env_ellieCourtyard_witherstorm.dlog" then
    restore()
  end
  return setDialog(dialog, ...)
end
