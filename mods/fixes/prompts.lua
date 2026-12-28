-- A prompt of a quick time event that has its place in the scene stays inside the frame. The game draws it where its
-- chore puts it, and on another lane of a chase that place can be at the edge of the frame or beyond it
-- (Q-ep106-canyon-qte-offscreen-prompt).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- Half the size of a prompt at the scale 1, with the ring of its timer, and the space to the edge as a share of the
-- frame.
local half, space = 0.35, 0.02

local arrows = { up = true, down = true, left = true, right = true }

-- The prompts that the player sees by the name of their agent. Each has the agent that the chore moves and the place
-- of it in the last frame.
local shown = {}

-- The place `at` along one axis of the camera for a prompt with half the size `size`, whose centre is at the share
-- `screen` of the frame.
local function inside(at, screen, size)
  local off = math.abs(screen - 0.5)
  if off < 0.05 or at == 0 then
    return at
  end
  local most = 0.5 - space - size * off / math.abs(at)
  if most <= 0 or off <= most then
    return at
  end
  return at * most / off
end

local function keepInside(name, prompt)
  if not AgentExists(name) or AgentIsHidden(name) then
    return prompt.asked
  end
  local place, camera = AgentGetWorldPos(prompt.parent), AgentGetCamera(name)
  -- The chore lets go of the prompt, which then goes back to the middle of the scene.
  local gone = not prompt.asked and prompt.place and VectorDistance(place, prompt.place) > 3
  prompt.place = place
  local eye = camera and not gone and AgentWorldToLocal(camera, place)
  if eye and eye.z > 0.1 then
    local screen, scale = AgentGetScreenPos(prompt.parent), AgentGetProperty(name, "Render Axis Scale")
    local size = half * (scale and scale.x or 1)
    local x, y = inside(eye.x, screen.x, size), inside(eye.y, screen.y, size)
    if x ~= eye.x or y ~= eye.y then
      eye.x, eye.y = x, y
      AgentSetWorldPos(name, AgentLocalToWorld(camera, eye))
      prompt.moved = true
      return true
    end
  end
  if prompt.moved then
    AgentSetWorldPos(name, place)
    prompt.moved = false
  end
  return not gone
end

local function ask(qte, action)
  if qte.mProps["QTE - UI Enable In-World"] then
    local parent = "ui_actionInWorld_" .. action
    local name = parent .. (arrows[action] and "_arrow" or "_icon")
    local prompt = shown[name] or { parent = parent }
    prompt.asked = true
    shown[name] = prompt
  end
end

local function answered()
  for _, prompt in pairs(shown) do
    prompt.asked = false
  end
end

for name, before in pairs{
  QTE_UI_ShowPrompt = ask,
  QTE_UI_ShowTimedButton = ask,
  QTE_UI_ShowSuccess = answered,
  QTE_UI_ShowFailure = answered,
  QTE_UI_DoTimedButtonSuccess = answered,
} do
  local call, added = _G[name], guard(before)
  _G[name] = function(...)
    added(...)
    return call(...)
  end
end

-- The last callbacks of the frame move the camera, thus the prompts follow them.
local update = guard(function()
  for name, prompt in pairs(shown) do
    if not keepInside(name, prompt) then
      shown[name] = nil
    end
  end
end)

local postUpdate = EnginePostUpdate
_G.EnginePostUpdate = function(...)
  postUpdate(...)
  update()
end
