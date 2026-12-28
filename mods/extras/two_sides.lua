-- The option Look Both Ways. A question with two answers that are two places in the room lets the player look at each
-- one first, as the choosers of Season Two do. The question, its buttons and its time stay as they are. The camera of
-- the scene goes to a side with a key, the stick or the pointer at the edge, and back with the other direction.
-- A script of a place gives the shots by the chore that plays as the question opens. The `left` one shows what is on
-- the left of the frame while the question waits, and the `right` one what is on the right. A shot has the camera's
-- place, its front and the height of its view in degrees. With `near` the frame leaves out all that is closer to the
-- camera in metres, for a camera whose place is behind a wall or a stair.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local interface, keys = "ui_peek", "Peek"
local view, near = "Field of View", "Clip Plane - Near"
local arrows = { [-1] = "ui_peek_arrow3", [1] = "ui_peek_arrow4" }
-- The seconds of the way to a side, and the part of the frame at its edge in which the pointer counts, as in Peek.lua.
local way, edge = 0.5, 0.075
-- The part of the way after which `near` counts. All of it goes in one frame, as a slow plane would slice a person open.
local past = 0.35

-- The question that is open now, or nil.
local open

local function eased(part) return part * part * (3 - 2 * part) end

-- A question can wait on after its chore has ended. Its choices are there until the answer.
local function waits(id)
  local choices = DlgIsRunning(id) and DlgGetChoices(id)
  return choices and #choices > 0
end

-- The turn and the nod of a front in degrees, as a camera's rotation has them.
local function angles(front)
  return math.deg(math.atan2(front.x, front.z)), -math.deg(math.asin(math.max(-1, math.min(front.y, 1))))
end

-- An arrow shows while there is a side in its direction.
local function point()
  for direction, arrow in pairs(arrows) do
    local on = open and open.side ~= direction
    if AgentExists(arrow) and on == AgentIsHidden(arrow) then
      ChorePlay(on and "ui_peek_arrowShow.chore" or "ui_peek_arrowHide.chore", 100, "default", arrow)
    end
  end
end

local function step(direction)
  if not open then return end
  open.side = math.max(-1, math.min(open.side + direction, 1))
  point()
end

-- The keys and the stick of the game's own peeks. They are free while a question waits.
for name, direction in pairs{ Peek_OnLeft = -1, Peek_OnRight = 1 } do
  local original = _G[name]
  _G[name] = function(event, ...)
    if not open then return original(event, ...) end
    if Input_IsBegin(event) then guard(step)(direction) end
  end
end
local stick = Peek_OnLeftStick
_G.Peek_OnLeftStick = function(event, ...)
  if not open then return stick(event, ...) end
  local away = math.abs(event.x) > 0.5
  if away and not open.away then guard(step)(event.x > 0 and 1 or -1) end
  open.away = away
end

-- The pointer counts once each time it comes from the middle to an edge.
local function pointer()
  local at = CursorGetPos()
  local side = at and (at.x < edge and -1 or at.x > 1 - edge and 1) or 0
  if side ~= 0 and open.pointer == 0 then step(side) end
  open.pointer = side
end

local function release(camera)
  local own = AgentGetTransientProperties(camera)
  PropertyRemove(own, view)
  PropertyRemove(own, near)
end

local function move()
  local camera, now = open.camera, open.now
  -- The scene moves its camera in each frame. A place that is still the one of the last look is no news of the scene.
  local at = AgentGetWorldPos(camera)
  if not (open.last and VectorDistance(at, open.last) < 0.00001) then
    open.at, open.turn, open.nod = at, angles(AgentGetForwardVec(camera))
  end
  local rate = GetFrameTime() / way
  now = now < open.side and math.min(now + rate, open.side) or math.max(now - rate, open.side)
  open.now = now
  if now == 0 then
    if open.last then release(camera) end
    open.last = nil
    return
  end
  local shot, part = now < 0 and open.shots.left or open.shots.right, eased(math.abs(now))
  local turn, nod = angles(Vector(unpack(shot.front)))
  local round = (turn - open.turn + 180) % 360 - 180
  open.last = open.at + (Vector(unpack(shot.at)) - open.at) * part
  AgentSetWorldPos(camera, open.last)
  AgentSetWorldRot(camera, Vector(open.nod + (nod - open.nod) * part, open.turn + round * part, 0))
  local own = AgentGetTransientProperties(camera)
  if not PropertyIsLocal(own, view) then
    open.view = AgentGetProperty(camera, view)
    PropertyCreate(own, view, "float", open.view)
  end
  PropertySet(own, view, open.view + (shot.view - open.view) * part)
  local cut = shot.near ~= nil and part > past
  if cut and not PropertyIsLocal(own, near) then PropertyCreate(own, near, "float", shot.near) end
  if not cut then PropertyRemove(own, near) end
end

local look

local function close()
  if not open then return end
  local camera = open.camera
  open = nil
  Callback_OnPostUpdate:Remove(look)
  InputMapperActivate(keys, false)
  release(camera)
  if SceneIsActive(interface) then SceneRemove(interface) end
end

look = guard(function()
  if not open then return end
  if not waits(open.id) then return close() end
  pointer()
  move()
end)

return function(places)
  scenes.starts(places, "both_ways", function(id, _, shots)
    SceneAdd(interface)
    while not SceneIsActive(interface) do WaitForNextFrame() end
    if not waits(id) then return SceneRemove(interface) end
    local camera = AgentGetName(SceneGetCamera(AgentGetScene("Jesse")))
    open = { id = id, shots = shots, camera = camera, side = 0, now = 0, pointer = 2 }
    InputMapperActivate(keys, true)
    point()
    Callback_OnPostUpdate:Add(look)
  end)
end
