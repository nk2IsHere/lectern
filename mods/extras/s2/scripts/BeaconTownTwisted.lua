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
-- head drift by an amount in a period, and the head never stands still.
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
  -- The happy mood of the line has both brows up under the hair. They come down, and then the left one goes up alone.
  { file = "jesse_face_moodNormalA", place = 0.487, keys = { { 0.5, 0 }, { 1.05, 1 } } },
  { file = "minecraftGM_face_browLUp_add", place = 0.487,
    keys = { { 1.17, 0 }, { 1.33, 0.95 }, { 1.5, 0.82 }, { 2.05, 0.82 }, { 2.35, 0.45 } } },
  { file = "jesse_face_browsDown_add", place = 0.487,
    keys = { { 1.38, 0 }, { 1.76, 0.35 }, { 1.88, 0.9 }, { 2.2, 0.35 } } },
  -- The lids smile with the mouth.
  { file = "jesse_face_squint_add", place = 0.487,
    keys = { { 1, 0 }, { 1.55, 0.35 }, { 2.05, 0.35 }, { 2.4, 0.2 } } },
  -- A blink as the head sets off, and the wink with the eye at the camera, as in Ep202. borrow.yml gives this episode
  -- the clip of the wink. There is none in a game folder without Ep202.
  { file = "jesse_face_blink", place = 0.5, keys = { { 0.4, 0 }, { 0.46, 1 }, { 0.48, 1 }, { 0.6, 0 } } },
  { file = "jesse_face_blinkRight", place = 0.5,
    keys = { { 1.8, 0 }, { 1.86, 1 }, { 1.94, 1 }, { 2.08, 0 } } },
}
-- Above the 9900 of the scene.
local priority = 12000

-- The mouths of Jesse are meshes that take turns, and the closed ones are straight lines. The raised corners of the
-- open grin are squares of half a pixel of the face at the ends of its line. Two such squares of our own rise from the
-- ends of the wide closed line, one after the other. The places are in metres from the joint of the head.
local line, mouth = "Mesh skM1_jesse201_mouth%s - Visible", "HappyC"
local corners = {
  { name = "obj_extraSmileLeft", x = 0.111, keys = { { 0.95, 0 }, { 1.42, 1 }, { 2.05, 1 }, { 2.38, 0.55 } } },
  { name = "obj_extraSmileRight", x = -0.11, keys = { { 1.2, 0 }, { 1.68, 0.5 }, { 2.05, 0.5 }, { 2.38, 0.2 } } },
}
local size, level, face = 0.0315, 0.112, 0.2219
local cube, clay, white = "obj_blockClayNatural201.prop", "tile_clayNaturalA.d3dtx", "color_FFFFFF.d3dtx"
-- The colour of the line in the texture of the face.
local lip = { 135 / 255, 79 / 255, 45 / 255, 1 }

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
  local controller = PlayAnimation("Jesse", clip.file .. ".anm", priority + index)
  if controller then
    ControllerPause(controller)
    ControllerSetContribution(controller, 0)
  end
  return controller
end

local function keep(clip, controller, time)
  if not controller then return end
  local part, place, sway, runs = counts(clip.keys, time), clip.place, clip.sway, clip.runs
  if sway then
    local since = time - clip.keys[1][1]
    part = part + sway[1] * eased(since) * math.sin(2 * math.pi * since / sway[2])
  end
  if runs then place = math.max(0, math.min((time - runs[1]) / (runs[2] - runs[1]), 1)) end
  ControllerSetTimePercent(controller, place)
  ControllerSetContribution(controller, math.max(0, part))
end

-- The squares have the light of Jesse, whose lamps are for Jesse alone.
local function smile()
  local jesse = AgentGetProperties("Jesse")
  for _, corner in ipairs(corners) do
    local name = corner.name
    AgentCreate(name, cube, Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene("Jesse"))
    ShaderOverrideTexture(name, clay, white)
    AgentSetProperty(name, "Render Diffuse Color", Color(unpack(lip)))
    AgentSetProperty(name, "Render Global Scale", size)
    AgentSetProperty(name, "Render EnvLight Shadow Cast Enable", false)
    for _, key in ipairs{ "Render CinLight Rig", "Render EnvLight Group" } do
      AgentSetProperty(name, key, PropertyGet(jesse, key))
    end
    AgentAttachToNode(name, "Jesse", "head")
    AgentSetRot(name, Vector(0, 0, 0))
    AgentHide(name, true)
  end
end

local function raise(time)
  for _, corner in ipairs(corners) do
    local part = counts(corner.keys, time)
    if part > 0 and AgentIsHidden(corner.name) then AgentHide(corner.name, false) end
    AgentSetPos(corner.name, Vector(corner.x, level + size * part, face))
  end
end

-- Keeps the wide closed mouth, as the clips of the face bring mouths of their own. Gives the keys back with nil.
local function close(shape)
  local own = AgentGetTransientProperties("Jesse")
  for _, name in ipairs{ "Default", "Happy", "HappyB", "HappyC" } do
    local key = line:format(name)
    if shape then PropertyCreate(own, key, "bool", name == shape) else PropertyRemove(own, key) end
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
    for _, controller in pairs(playing) do ControllerKill(controller) end
    for _, corner in ipairs(corners) do AgentDestroy(corner.name) end
    close(nil)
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
    raise(time)
  end)
  AgentCreate(carrier, "group.prop", start, Vector(0, 0, 0), AgentGetScene(target))
  AgentAttach(target, carrier)
  for index, clip in ipairs(clips) do playing[index] = play(clip, index) end
  smile()
  close(mouth)
  Callback_OnPostUpdate:Add(look)
  Callback_DialogOnExchangeBegin:Add(ended)
end)
