-- The option A Look at You. Jesse says goodbye into the camera in one ending of Ep205, with the eyes and a smirk. In the
-- other one Jesse looks past it. After the last line there the eyes go to the camera here, the head follows, and Jesse
-- smirks and winks once. The scene stops for that, as it cuts half a second later.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local scene = "env_beaconTownTwisted_return_cs_finalChoice_28.chore"
-- The second of the scene in which the line is over, and the seconds of the stop.
local from, hold = 8.9, 1.35

-- The eyes follow the first agent. The mood of Jesse puts it onto its parent in each frame, before the scripts have their
-- turn. The parent is an agent of our own here, and that one goes to the camera. The eyes aim a quarter of a metre below.
local target, parent, carrier, camera = "obj_lookAtJesseEyes", "obj_lookAtJesse", "obj_extraLook", "cam_cutsceneChore"
local above = 0.25

-- The clips of the game, with priorities above the 9900 of the scene. Each one is held at a place in its length, and counts
-- by `most` from a second on. The seconds are those since the line, with the time that a clip takes to come. The first one
-- turns the head by 23 degrees when it counts in full, which would be right into the camera. The other one is a smile with
-- raised corners and one raised brow.
local clips = {
  { file = "minecraftGM_headGesture_lookRight_add.anm", priority = 12000, place = 0.487, from = 0.08, takes = 0.3, most = 0.75 },
  { file = "jesse_face_moodSarcasticA.anm", priority = 12001, place = 0.483, from = 0.28, takes = 0.17, most = 1 },
}
-- The wink, as in Ep202, with the seconds in which the eye closes, stays shut and opens. borrow.yml gives this episode the
-- clip. There is no wink in a game folder without Ep202.
local wink = { file = "jesse_face_blinkRight.anm", priority = 12002, from = 0.85, takes = 0.19, shut = 0.13 }
-- The seconds in which the eyes go to the camera.
local dart = 0.06

local function eased(time)
  time = math.max(0, math.min(time, 1))
  return time * time * (3 - 2 * time)
end

local function play(clip)
  local controller = PlayAnimation("Jesse", clip.file, clip.priority)
  if controller then
    ControllerPause(controller)
    ControllerSetContribution(controller, 0)
  end
  return controller
end

local function keep(controller, percent, contribution)
  if not controller then return end
  ControllerSetTimePercent(controller, percent)
  ControllerSetContribution(controller, contribution)
end

scenes.starts({ [scene] = true }, "camera_look", function(id, chore)
  scenes.atEnd(id, chore, function() Sleep(hold) end)
  if not (scenes.reach(id, chore, from) and AgentExists(target) and AgentExists(camera)) then return end
  local start, time, playing = AgentGetWorldPos(target), 0, {}
  local look, ended
  local function finish()
    Callback_OnPostUpdate:Remove(look)
    Callback_DialogOnExchangeBegin:Remove(ended)
    for _, controller in pairs(playing) do ControllerKill(controller) end
    AgentAttach(target, parent)
    -- An agent keeps its place in the world as it is attached.
    AgentSetPos(target, Vector(0, 0, 0))
    AgentDestroy(carrier)
  end
  -- The next scene begins with a cut, and Jesse is as before from its first frame on.
  ended = guard(function(_, _, dialog)
    if dialog == id then finish() end
  end)
  look = guard(function()
    if not scenes.controller(id, chore) then return finish() end
    time = time + GetFrameTime()
    local seen = AgentGetWorldPos(camera) + Vector(0, above, 0)
    AgentSetWorldPos(carrier, start + (seen - start) * eased(time / dart))
    for _, clip in ipairs(clips) do
      keep(playing[clip], clip.place, clip.most * eased((time - clip.from) / clip.takes))
    end
    local since, whole = time - wink.from, 2 * wink.takes + wink.shut
    keep(playing[wink], math.max(0, math.min(since / whole, 1)), eased(math.min(since, whole - since) / wink.takes))
  end)
  AgentCreate(carrier, "group.prop", start, Vector(0, 0, 0), AgentGetScene(target))
  AgentAttach(target, carrier)
  for _, clip in ipairs(clips) do playing[clip] = play(clip) end
  playing[wink] = play(wink)
  Callback_OnPostUpdate:Add(look)
  Callback_DialogOnExchangeBegin:Add(ended)
end)
