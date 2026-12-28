-- The player points at the cauldron to empty the bucket into it, as at the bucket before and the rose after. The note
-- beside the beat asks for that, and the prompt is a key (Q-ep107-last-cauldron-button-qte).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local name, prompt = "qte_underground", "QTE Prompt - 1"

local attach = guard(function(agent)
  if AgentGetName(agent) ~= name then
    return
  end
  local qte = agent.mProps
  PropertyAddKeyCallback(qte, prompt, guard(function(_, value)
    -- The key of the beat is also that of the spider. The two differ in the scene that follows a failure.
    if value == "a" and qte["QTE - On Failure Play Dialog"] == "cs_failLastCaudron" then
      qte[prompt] = "obj_cauldronLabMesa02"
    end
  end))
end)

EngineAddOnAgentSetupCallback(attach)
if AgentExists(name) then
  attach(AgentFind(name))
end
