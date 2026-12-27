-- A held direction leads the player along a path of a chore until its end. The game compares the direction with that of
-- the path on every frame, and a camera that turns with the path takes a key that is held out of it. The free walk
-- keeps the meaning of a held direction in the same way (Q-ep105-invisibility-move-cone).
local PrismUI, Mod = ...

local setStick, start = ChoredMovement_SetJoystickDirection, ChoredMovement_Start

-- The largest change of the stick, as a cosine of 30 degrees, that is still the direction it began with.
local same = 0.866

local mover -- the agent on the path, or nil for the player
local held -- the direction that the player holds, as it was when the movement began
local way = 0 -- the way along the path that the direction led to, 1, -1 or 0
local along = Vector() -- the stick for that way
local wait = 0 -- the ticks until the game has compared a new direction with the path

local function flat(v)
  return v.x, v.z, v.x * v.x + v.z * v.z
end

-- Points `along` to the way along the path as the camera of the player sees it now. False when it cannot.
local function point()
  local agent = mover or Game_GetPlayer()
  local camera = AgentGetCamera(agent)
  local axis = AgentGetProperty(agent, "Chored Movement - Axis Agent")
  if axis ~= "" and AgentExists(axis) then
    agent = axis
  end
  local px, pz = flat(AgentGetForwardVec(agent, true))
  local rx, rz, r = flat(AgentGetRightVec(camera, true))
  local fx, fz, f = flat(AgentGetForwardVec(camera, true))
  if r < 0.0001 or f < 0.0001 then
    return false
  end
  local x, y = (px * rx + pz * rz) / r, (px * fx + pz * fz) / f
  local length = math.sqrt(x * x + y * y)
  if length < 0.0001 then
    return false
  end
  along.x, along.y = way * x / length, way * y / length
  return true
end

_G.ChoredMovement_Start = function(agent, ...)
  mover, held, way = agent, nil, 0
  return start(agent, ...)
end

_G.ChoredMovement_SetJoystickDirection = function(direction)
  local x, y = direction.x, direction.y
  local length = math.sqrt(x * x + y * y)
  if length < 0.5 then
    held, way = nil, 0
  elseif held and (x * held.x + y * held.y) / length > same then
    -- The tick below leads on.
    if way ~= 0 then
      return
    end
  else
    held, way, wait = { x = x / length, y = y / length }, 0, 2
  end
  return setStick(direction)
end

Mod.EveryTick(function()
  if not held or not ChoredMovement_IsActive() then
    return
  end
  if wait > 0 then
    wait = wait - 1
    return
  end
  if way == 0 then
    way = ChoredMovement_GetMoveDir()
  end
  if way ~= 0 and point() then
    setStick(along)
  end
end)
