-- One verb at the pointer is lit at a time. The game lights the verb that the pointer reaches and forgets the one that
-- it came from, which stays yellow (Q-ui-reticle-verb-highlight-sticks).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local verbs = { "ui_reticle_icon1", "ui_reticle_icon2", "ui_reticle_icon3", "ui_reticle_icon4" }

local function isLit(verb)
  return AgentExists(verb) and not AgentIsHidden(verb) and AgentGetProperty(verb, "Text Color").b < 0.6
end

local update = guard(function()
  local first
  for _, verb in ipairs(verbs) do
    if isLit(verb) then
      if first then
        local under = AgentAtLogicalScreenPos(ReticleController_GetScreenPos())
        local name = under and AgentGetName(under)
        for _, other in ipairs(verbs) do
          if other ~= name and isLit(other) then
            ChorePlayOnAgent("ui_reticle_iconDeselect.chore", other)
          end
        end
        return
      end
      first = verb
    end
  end
end)

local postUpdate = EnginePostUpdate
_G.EnginePostUpdate = function(...)
  postUpdate(...)
  update()
end
