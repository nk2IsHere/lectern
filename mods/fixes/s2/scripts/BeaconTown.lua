-- The free walk begins with a piece of music that is 13 dB louder than the one before it at the same volume
-- (Q-ep201-freewalk-music-loud). chores.yml lets it begin at the level of the piece before, and here it rises to its own.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local music = "audioScene_musicInterfaceaudio"
local volume = "Sound Music - Volume"
local low, own = 0.067, 0.3 -- the volume that chores.yml gives it and the one of the game
local rise = 20 -- seconds

local time = nil -- since the music began, while it rises
local last = nil -- the volume that this file gave it

local function set(props, value)
  last = value
  PropertySet(props, volume, value)
end

local function update()
  if not AgentExists(music) then
    return
  end
  local props = AgentGetRuntimeProperties(music)
  if not PropertyExists(props, volume) then
    return
  end
  local now = PropertyGet(props, volume)
  if not time then
    if math.abs(now - low) < 0.001 then
      time, last = 0, now
    end
    return
  end
  -- The game gives the music another volume, such as for the next scene.
  if now ~= last then
    time = nil
    return
  end
  time = time + GetFrameTime()
  -- Even steps for the ear.
  set(props, math.min(own, low * (own / low) ^ (time / rise)))
  if time >= rise then
    time = nil
  end
end

Mod.EveryTick(guard(update))

-- A save in between would keep the volume that it has then.
local save = SaveGameToBundle
_G.SaveGameToBundle = function(...)
  guard(function()
    if time and AgentExists(music) then
      set(AgentGetRuntimeProperties(music), own)
      time = nil
    end
  end)()
  return save(...)
end
