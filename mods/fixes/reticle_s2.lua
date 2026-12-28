-- Two corrections of the names and the verbs at the pointer in Season Two.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local noun = "ui_reticle_textNoun"
local verbs = { "ui_reticle_icon1", "ui_reticle_icon2", "ui_reticle_icon3", "ui_reticle_icon4" }
local alpha = "Render Constant Alpha"

-- True while this file has taken the box of the name away.
local bare = false

-- The box behind the name of an object goes with the name. The chore that hides a name fades its text alone, and the
-- one that hides the box is often stopped in its first frame as the pointer runs along an edge
-- (Q-ui-reticle-empty-noun-box).
local keepBox = guard(function()
  if not AgentExists(noun) then
    bare = false
    return
  end
  local empty = AgentGetProperty(noun, "Text String") == "" or AgentGetProperty(noun, "Text Alpha Multiply") <= 0
  local shows = AgentGetProperty(noun, alpha)
  if empty and shows > 0 then
    AgentSetProperty(noun, alpha, 0)
    bare = true
  elseif bare and not empty then
    if shows <= 0 then
      AgentSetProperty(noun, alpha, 1)
    end
    bare = false
  end
end)

-- A single verb is lit from the start, as a click on its object runs it. The game lights it only under the pointer
-- (Q-ui-s2-highlight-under-pointer).
local lightSingle = guard(function()
  if not Input_UseCursor() or Reticle_IsCombatMode() or not Reticle_GetSelectedAgent() then
    return
  end
  local single
  for _, verb in ipairs(verbs) do
    if AgentExists(verb) and not AgentIsHidden(verb) then
      if single then
        return
      end
      single = verb
    end
  end
  if not single then
    return
  end
  local color, agent = AgentGetProperty(single, "Text Color"), AgentFind(single)
  -- A lit verb has black letters.
  if color.r + color.g + color.b > 0.1 then
    if agent.selectController then
      ControllerKill(agent.selectController)
    end
    agent.selectController = ChorePlayOnAgent("ui_reticle_iconSelect.chore", single)
    ControllerSetSoundVolume(agent.selectController, 0)
    -- The box behind a lit verb is as long as its text.
    local low, high = TextGetWorldExtents(single)
    local most = AgentGetProperty(single, kExtentsMax).x - AgentGetProperty(single, kExtentsMin).x
    local share = math.min(math.max(-low.x, high.x) / most, 1)
    ChoreGoToPauseAndKill("ui_reticle_verbBackingLength", share, "default", single)
  end
end)

local postUpdate = EnginePostUpdate
_G.EnginePostUpdate = function(...)
  postUpdate(...)
  keepBox()
  lightSingle()
end
