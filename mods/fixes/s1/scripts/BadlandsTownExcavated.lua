-- The music of the headset plays in the views of the townsperson whom Jesse controls, and the lab is silent between
-- them. The game lets a thin copy of it play on beside Jesse in the lab (Q-ep107-vr-music-futz).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local emitter = "audio_music_VR"
local volume = "Sound Event Emitter - Volume"
local near = 100 -- metres from the emitter in the lab to the camera, up to which the game takes the thin copy
local out, back = 0.15, 0.1 -- the seconds in which the music fades out and comes back
local gap = 2 -- the frames for which a dialog has no camera of its own between two views of the lab

local full = nil -- the volume that the scene gave the music, while it is not at that volume
local last = nil -- the volume that this file gave it
local level = 1 -- the part of the volume that plays
local away = 0 -- the frames since the last view of the lab

local function set(props, value)
  last = value
  PropertySet(props, volume, value)
end

local function update()
  if not AgentExists(emitter) then
    return
  end
  local camera = SceneGetCamera(AgentGetScene(emitter))
  local props = AgentGetRuntimeProperties(emitter)
  if not camera or not PropertyExists(props, volume) then
    return
  end
  local time = GetFrameTime()
  if VectorDistance(AgentGetWorldPos(camera), AgentGetWorldPos(emitter)) < near then
    away = 0
    level = math.max(0, level - time / out)
  else
    away = away + 1
    if away > gap then
      level = math.min(1, level + time / back)
    end
  end
  local now = PropertyGet(props, volume)
  if not full or now ~= last then
    full = now
  end
  if level < 1 then
    set(props, full * level)
  elseif now ~= full then
    set(props, full)
  end
end

Mod.EveryTick(guard(update))

-- A save holds the volume of the scene. It would keep the silence of the lab without this mod.
local save = SaveGameToBundle
_G.SaveGameToBundle = function(...)
  guard(function()
    if full and level < 1 and AgentExists(emitter) then
      set(AgentGetRuntimeProperties(emitter), full)
    end
  end)()
  return save(...)
end
