-- The verbs of the object under the pointer stay inside the frame. The game opens them at the object's dot, which can be
-- beyond the edge while the pointer is on the object itself. Nothing there can be pointed at
-- (Q-ep202-sculpture-room-verbs-off-screen).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local verbs = { "ui_reticle_icon1", "ui_reticle_icon2", "ui_reticle_icon3", "ui_reticle_icon4" }
local parent = "ui_reticle_expandParent"

-- The space to the edge as a share of the frame.
local space = 0.01

-- The change of a place that brings the part from `low` to `high` of an axis inside the frame.
local function change(low, high)
  if high > 1 - space then
    return math.max(1 - space - high, space - low)
  end
  return math.max(space - low, 0)
end

-- The shares of the frame at which the reticle's camera sees the place `at`.
local function screen(camera, at)
  local p = CameraGetScreenPosFromWorldPos(camera, at)
  return p.x, p.y
end

local edges
if TextGetWorldExtents then
  -- Half the width and the height of a verb's icon in the units of the reticle's scene.
  local half = 0.4
  -- The extents of each verb's text, measured once for a text.
  local texts = {}

  -- Two corners of the verb's icon with its text.
  function edges(verb, camera)
    local place, offset = AgentGetWorldPos(verb), AgentGetProperty(verb, "Text Offset")
    local text, known = AgentGetProperty(verb, "Text String"), texts[verb]
    if not known or known.text ~= text then
      known = { text = text }
      known.low, known.high = TextGetWorldExtents(verb)
      texts[verb] = known
    end
    local start = place.x - offset.x
    local from, to = math.min(start + known.low.x, place.x - half), math.max(start + known.high.x, place.x + half)
    local left, top = screen(camera, Vector(from, place.y + half, place.z))
    return left, top, screen(camera, Vector(to, place.y - half, place.z))
  end
else
  -- Two corners of the box in which a click takes the verb. Season One draws its verb in there.
  function edges(verb, camera)
    local left, top = screen(camera, AgentLocalToWorld(verb, AgentGetProperty(verb, kExtentsMin)))
    return left, top, screen(camera, AgentLocalToWorld(verb, AgentGetProperty(verb, kExtentsMax)))
  end
end

local update = guard(function()
  if not AgentExists(parent) then
    return
  end
  local left, right, top, bottom
  local camera
  for _, verb in ipairs(verbs) do
    if AgentExists(verb) and not AgentIsHidden(verb) then
      camera = camera or AgentGetCamera(verb)
      local x0, y0, x1, y1 = edges(verb, camera)
      left, right = math.min(left or x0, x0, x1), math.max(right or x0, x0, x1)
      top, bottom = math.min(top or y0, y0, y1), math.max(bottom or y0, y0, y1)
    end
  end
  if not left then
    return
  end
  local x, y = change(left, right), change(top, bottom)
  if x ~= 0 or y ~= 0 then
    local at = AgentGetLogicalScreenPos(parent)
    AgentSetWorldPosFromLogicalScreenPos(parent, Vector(at.x + x, at.y + y))
  end
end)

local postUpdate = EnginePostUpdate
_G.EnginePostUpdate = function(...)
  postUpdate(...)
  update()
end
