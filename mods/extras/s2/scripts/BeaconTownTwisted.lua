-- The option A Look at You. Jesse says goodbye into the camera in one ending of Ep205, with the eyes and a smirk. In
-- the other one Jesse looks past it. After the last line there Jesse finds the camera here, smiles into it and winks.
-- Each part of the face has a start, a length and a curve of its own, as a face that moves as one is a mask.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local scene = "env_beaconTownTwisted_return_cs_finalChoice_28.chore"
-- The second of the scene in which the line is over, and the seconds for which the scene stops before its cut.
local from, hold = 8.9, 1.95

-- The eyes follow the first agent. The mood of Jesse puts it onto its parent in each frame, before the scripts have
-- their turn. The parent is an agent of our own here, and that one goes to the camera. The eyes aim a quarter of a
-- metre below.
local target, parent, carrier, camera = "obj_lookAtJesseEyes", "obj_lookAtJesse", "obj_extraLook", "cam_cutsceneChore"
local above = 0.25

-- The parts. The keys are seconds since the line with what the part counts there, and the way between two keys is slow
-- at both ends. A clip is held at `place` in its length, or runs with the seconds in `runs`. `sway` lets a part of the
-- head drift by an amount in a period, and the head never stands still. A clip can count several `times`.
local eyes = { { 0.25, 0 }, { 0.3, 1 } }
local clips = {
  -- The turn is 21 degrees when it counts in full, and the tilt 4. The tilt also turns the head back by 6. The head
  -- goes a little too far that way and comes back.
  { file = "minecraftGM_headGesture_lookRight_add", place = 0.487, sway = { 0.04, 1.7 },
    keys = { { 0.44, 0 }, { 0.95, 0.83 }, { 1.14, 0.9 }, { 1.36, 0.975 } } },
  { file = "minecraftGM_headGesture_tiltLeft_add", place = 0.487, sway = { 0.09, 2.3 },
    keys = { { 0.68, 0 }, { 1.36, 1 } } },
  -- It sinks a little after the line, and dips on the way, as tilt and breath lift the chin.
  { file = "minecraftGM_headGesture_lookDown_add", place = 0.487, sway = { 0.03, 1.3 },
    keys = { { 0, 0 }, { 0.48, 0.08 }, { 0.8, 0.2 }, { 1.55, 0.3 } } },
  { file = "skM1_minecraftGM_deepBreath_add", runs = { 0, 2.6 },
    keys = { { 0, 0 }, { 0.5, 0.4 }, { 2.6, 0.4 } } },
  -- The happy mood of the line has both brows up under the hair. They come down by four times the way of a clip, and
  -- then the left one goes up alone. They also sink a little with the wink.
  { file = "jesse_face_browsDown_add", place = 0.487, keys = { { 0.5, 0 }, { 1.05, 1 } } },
  { file = "jesse_face_browsDown_add", place = 0.487, times = 3,
    keys = { { 0.5, 0 }, { 1.05, 1 }, { 1.62, 1 }, { 1.76, 0 }, { 1.98, 0 }, { 2.11, 0.2 }, { 2.38, 0 } } },
  { file = "minecraftGM_face_browLUp_add", place = 0.487,
    keys = { { 1.17, 0 }, { 1.33, 0.9 }, { 1.5, 0.78 }, { 1.62, 0.78 }, { 1.76, 0.25 } } },
  -- The smile, with a shape of its own for both brows and a mouth. The game takes the mouth of the highest clip that
  -- counts at least half as much as the one that counts most. The rest stays with the mood, whose lids are wide open.
  { file = "jesse_face_moodSarcasticA", place = 0.483, keys = { { 1.62, 0 }, { 1.76, 0.7 } } },
  -- A blink as the head sets off, and the wink with the eye at the camera, as in Ep202. borrow.yml gives this episode
  -- the clip of the wink. There is none in a game folder without Ep202.
  { file = "jesse_face_blink", place = 0.5, keys = { { 0.4, 0 }, { 0.46, 1 }, { 0.48, 1 }, { 0.6, 0 } } },
  { file = "jesse_face_blinkRight", place = 0.5,
    keys = { { 2.03, 0 }, { 2.09, 1 }, { 2.17, 1 }, { 2.31, 0 } } },
}
-- Above the 9900 of the scene.
local priority = 12000

local function eased(part)
  part = math.max(0, math.min(part, 1))
  return part * part * (3 - 2 * part)
end

-- What a part with these keys counts at a time.
local function counts(keys, time)
  if time <= keys[1][1] then return keys[1][2] end
  for index = 2, #keys do
    local a, b = keys[index - 1], keys[index]
    if time < b[1] then return a[2] + (b[2] - a[2]) * eased((time - a[1]) / (b[1] - a[1])) end
  end
  return keys[#keys][2]
end

local function play(clip, index)
  local playing = {}
  for time = 1, clip.times or 1 do
    local controller = PlayAnimation("Jesse", clip.file .. ".anm", priority + index)
    if controller then
      ControllerPause(controller)
      ControllerSetContribution(controller, 0)
      playing[time] = controller
    end
  end
  return playing
end

local function keep(clip, playing, time)
  local part, place, sway, runs = counts(clip.keys, time), clip.place, clip.sway, clip.runs
  if sway then
    local since = time - clip.keys[1][1]
    part = part + sway[1] * eased(since) * math.sin(2 * math.pi * since / sway[2])
  end
  if runs then place = math.max(0, math.min((time - runs[1]) / (runs[2] - runs[1]), 1)) end
  for _, controller in ipairs(playing) do
    ControllerSetTimePercent(controller, place)
    ControllerSetContribution(controller, math.max(0, part))
  end
end

scenes.starts({ [scene] = true }, "camera_look", function(id, chore)
  scenes.atEnd(id, chore, function() Sleep(hold) end)
  if not (scenes.reach(id, chore, from) and AgentExists(target) and AgentExists(camera)) then return end
  local start, time, playing = AgentGetWorldPos(target), 0, {}
  local look, ended
  local function finish()
    Callback_OnPostUpdate:Remove(look)
    Callback_DialogOnExchangeBegin:Remove(ended)
    for _, controllers in ipairs(playing) do
      for _, controller in ipairs(controllers) do ControllerKill(controller) end
    end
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
    AgentSetWorldPos(carrier, start + (seen - start) * counts(eyes, time))
    for index, clip in ipairs(clips) do keep(clip, playing[index], time) end
  end)
  AgentCreate(carrier, "group.prop", start, Vector(0, 0, 0), AgentGetScene(target))
  AgentAttach(target, carrier)
  for index, clip in ipairs(clips) do playing[index] = play(clip, index) end
  Callback_OnPostUpdate:Add(look)
  Callback_DialogOnExchangeBegin:Add(ended)
end)
