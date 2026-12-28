-- The option Click the Weak Spot. Jesse jumps onto the big ghast of the prison maze and strikes the red spot on its
-- head. With the mouse the player can also click the spot. The key counts as before, and a controller has its button.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local qte, prompt = "quickTimeEvent", "QTE Prompt - 3"
local ghast, target = "SuperGhast", "obj_extraWeakSpot"

EngineAddOnAgentSetupCallback(guard(function(agent)
  if AgentGetName(agent) ~= qte then return end
  PropertyAddKeyCallback(agent.mProps, prompt, guard(function(_, value)
    -- The beat is the one that has this scene for a failure.
    if value ~= "a" or agent.mProps["QTE - On Failure Play Dialog"] ~= "cs_failGhastParkour" then return end
    if not (Mod.Option("weak_spot") and Input_UseCursor() and AgentExists(ghast)) then return end
    -- After three failures the game takes any key for a prompt, which it does for a single one only.
    if QTE_PlayerSucks(agent) then return end
    if not AgentExists(target) then
      AgentCreate(target, "useable.prop", Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene(agent))
      AgentAttach(target, ghast, false)
      -- The middle and the size of the spot on the ghast.
      AgentSetPos(target, Vector(0, 4.6, -0.6))
      AgentSetProperty(target, "Extents Min", Vector(-1.7, -0.3, -1.7))
      AgentSetProperty(target, "Extents Max", Vector(1.7, 0.3, 1.7))
      AgentSetProperty(target, "Game Selectable", false)
    end
    -- Each prompt of a list counts. The game stops at the first key as it shows them.
    agent.mProps[prompt] = target .. ",a"
  end))
end))

-- The prompt of the key ends as it does after the key itself.
local isTarget = guard(function(action) return string.lower(action) == string.lower(target) end)
local success = QTE_UI_ShowSuccess
_G.QTE_UI_ShowSuccess = function(agent, action, ...)
  return success(agent, isTarget(action) and "a" or action, ...)
end
