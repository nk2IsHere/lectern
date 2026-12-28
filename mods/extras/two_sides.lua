-- The option Look Both Ways. A question with two answers that are two places in the room lets the player look at each
-- one first, as the choosers of Season Two do. The question, its buttons and its time stay as they are. The camera of
-- the scene goes to a side with a key, the stick or the pointer at the edge, and back with the other direction.
-- A script of a place gives the shots by the chore that plays as the question opens. The `left` one shows what is on
-- the left of the frame while the question waits, and the `right` one what is on the right. A shot has the camera's
-- place, its front and the height of its view in degrees, and the number of the answer that belongs to it. A camera
-- whose place is behind or inside a thing also has `past`, the corners at which that thing ends. The frame then begins
-- behind the farthest of them, from the first frame of the way to the side to the last one of the way back. That keeps
-- the thing out, and every person before it, who would fill the frame as the camera goes by. `people` names those who
-- stay whole, even where a part of the thing shows.
-- A shot with `cut` has no way. The camera is there in the next frame, as in a counter shot of a film. That is for a
-- waiting shot from between those whom the question is about.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local interface, keys = "ui_peek", "Peek"
local view, near = "Field of View", "Clip Plane - Near"
local arrows = { [-1] = "ui_peek_arrow3", [1] = "ui_peek_arrow4" }
-- The seconds of the way to a side, and the part of the frame at its edge in which the pointer counts, as in Peek.lua.
local way, edge = 0.5, 0.075

-- The question that is open now, or nil.
local open

local function eased(part) return part * part * (3 - 2 * part) end

-- What is before the plane of `past` goes at once. The camera has its full speed then, which makes it a cut.
local function sudden(part) return 1 - (1 - part) * (1 - part) end

-- A question can wait on after its chore has ended. Its choices are there until the answer.
local function waits(id)
  local choices = DlgIsRunning(id) and DlgGetChoices(id)
  return choices and #choices > 0
end

-- The metres from a head's joint to the plane before it. A face is 0.3 m before the joint. The crown is 0.6 m above it
-- and comes nearer the more the camera looks down.
local function clear(front) return 0.65 + 0.7 * math.abs(front.y) end

-- With a mouse the interface draws the second of two answers on the left. Where the first one belongs to the left side,
-- they change places from the first frame of the buttons to the last one of the picked button, which stays longer than
-- the question. The letters of a pad keep their answers and their places.
local function shows()
  for index = 2, 3 do
    local button = "ui_dialog_mouse" .. index
    if AgentExists(button) and not AgentIsHidden(button) then return true end
  end
end
local function order(id)
  Choices_DrawFirstLeft(true)
  repeat WaitForNextFrame() until not waits(id) and not shows()
  Choices_DrawFirstLeft(false)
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

-- Whether the camera is where the last look put it. The scene has not moved it since then.
local function still(at) return open.last and VectorDistance(at, open.last) < 0.00001 end

local function release()
  local camera = open.camera
  local own = AgentGetTransientProperties(camera)
  PropertyRemove(own, view)
  PropertyRemove(own, near)
  if still(AgentGetWorldPos(camera)) then
    AgentSetWorldPos(camera, open.at)
    AgentSetWorldRot(camera, Vector(open.nod, open.turn, 0))
  end
  open.last = nil
end

local function move()
  local camera, now = open.camera, open.now
  local at = AgentGetWorldPos(camera)
  if not still(at) then
    open.at, open.turn, open.nod = at, angles(AgentGetForwardVec(camera))
  end
  local rate = GetFrameTime() / way
  now = now < open.side and math.min(now + rate, open.side) or math.max(now - rate, open.side)
  if (now < 0 and open.shots.left or open.shots.right).cut then now = open.side end
  open.now = now
  if now == 0 then
    if open.last then release() end
    return
  end
  local shot = now < 0 and open.shots.left or open.shots.right
  local part = (shot.past and sudden or eased)(math.abs(now))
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
  if not shot.past then return end
  local front, plane = AgentGetForwardVec(camera), 0
  for _, corner in ipairs(shot.past) do
    plane = math.max(plane, VectorDot(Vector(unpack(corner)) - open.last, front))
  end
  for _, name in ipairs(shot.people or {}) do
    plane = math.min(plane, VectorDot(AgentGetWorldPos(name, "head") - open.last, front) - clear(front))
  end
  if not PropertyIsLocal(own, near) then PropertyCreate(own, near, "float", plane) end
  PropertySet(own, near, plane)
end

local look

local function close()
  if not open then return end
  release()
  open = nil
  Callback_OnPostUpdate:Remove(look)
  InputMapperActivate(keys, false)
  if SceneIsActive(interface) then SceneRemove(interface) end
end

look = guard(function()
  if not open then return end
  -- The scene after the answer has the camera only from its second frame on. The look stays for the first one, as the
  -- shot of the question would flash up.
  if not waits(open.id) then
    if open.over then return close() end
    open.over = true
  end
  pointer()
  move()
end)

return function(places)
  scenes.starts(places, "both_ways", function(id, _, shots)
    if shots.left.answer == 1 and Choices_DrawFirstLeft then ThreadStart(order, id) end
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
