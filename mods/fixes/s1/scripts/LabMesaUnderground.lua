-- The player points at the cauldron to empty the bucket into it, as at the bucket before and the rose after. The note
-- beside the beat asks for that, and the prompt is a key (Q-ep107-last-cauldron-button-qte).
local PrismUI, Mod = ...

local prompt = "QTE Prompt - 1"

Callback_OnLogicReady:Add(function()
  local qte = AgentGetProperties("qte_underground")
  PropertyAddKeyCallback(qte, prompt, function(_, value)
    -- The key of the beat is also that of the spider. The two differ in the scene that follows a failure.
    if value == "a" and qte["QTE - On Failure Play Dialog"] == "cs_failLastCaudron" then
      qte[prompt] = "obj_cauldronLabMesa02"
    end
  end)
end)
