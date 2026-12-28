-- The option Gauntlet's Power. Wonderland gives everybody mining fatigue, and Jesse still takes a cage of obsidian apart
-- in seconds in the spire of Ep202. The gauntlet of the sea temple is on the hand with the pickaxe. It glows here while
-- Jesse mines, with the colour and the sounds of Ep201, and is out again as the pickaxe goes away.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local glow = "material_skM1_jesse201_gauntletPrismarine_obj_gauntletPrismarine_M - Emissive Intensity"
local light, hand = "light_extraGauntlet", "wrist_R"
local folder = "/Common/100+201 Common/Com SFX/Telltale custom SFX/Prismarine/Guantlet/SFX_prismarine_"

local cage, breaking = "obj_cageWonderlandSpireBlocks", "env_wonderlandSpire_escape_struggle_destroyShit_1.chore"
-- Jesse is at another block of the cage in each frame of the struggle. The light stays in the middle of the cage then, as
-- it would flicker with Jesse. Its reach at the hand and at the cage in metres.
local middle, near, wide = { -0.6, 100.2, 4 }, 2.5, 7
-- The cage loses a block in each 0.08 s of the scene. A pulse stands for some of them. In seconds of the scene.
local some, last = 0.65, 8.6
-- The least seconds between two pulses, those in which a pulse fades and those in which the glow comes and goes.
local least, fade, turn = 0.45, 0.22, 0.25
-- The glow between the pulses, a pulse and the one of the last blow, as parts of the glow in Ep201.
local stay, pulse, blow = 0.55, 0.7, 1.8

local on, asked, level, beat = false, 0, 0, 0
-- The place in the scene of the last pulse, the seconds since it, and whether the last blow is done.
local place, since, done = 0, 0, false

local function sound(name) SoundPlayEventByName(folder .. name) end

local function start()
  if not AgentExists(light) then
    AgentCreate(light, "module_env_light.prop", Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene("Jesse"))
    -- The colour is that of the light at the glove in Ep201.
    for key, value in pairs{ Type = 0, Mobility = 2, Color = Color(0.29, 1, 0.14, 1) } do
      AgentSetProperty(light, "EnvLight - " .. key, value)
    end
  end
  local own = AgentGetTransientProperties("Jesse")
  if not PropertyIsLocal(own, glow) then PropertyCreate(own, glow, "float", 0) end
  on, asked, level, beat = true, 1, 0, 0
  place, since, done = 0, 0, false
end

local function stop()
  on = false
  PropertyRemove(AgentGetTransientProperties("Jesse"), glow)
  if AgentExists(light) then AgentDestroy(light) end
end

-- The second of the struggle, or nil outside of it.
local function struggle()
  for _, controller in ipairs(AgentGetControllers(cage) or {}) do
    local name = ResourceGetName(ControllerGetChore(controller))
    if name and name:lower() == breaking:lower() then return ControllerGetTime(controller) end
  end
end

local function beats(now)
  -- The meter can sink, and the blocks come back.
  place = math.min(place, now)
  if now >= last and not done then
    done, beat = true, blow
    sound("guantlet_hit")
  elseif now - place >= some and since >= least then
    place, since, beat = now, 0, pulse
  end
end

Mod.EveryTick(guard(function()
  if not (AgentExists(cage) and AgentExists("Jesse")) then
    on = false
    return
  end
  local now = Mod.Option("gauntlet_power") and struggle()
  -- A game that starts at the struggle has no glow yet.
  if now and not on then start() end
  if not on then return end
  local step = GetFrameTime()
  since = since + step
  beat = beat * math.exp(-step / fade)
  if now then beats(now) end
  level = asked > level and math.min(level + step / turn, 1) or math.max(level - step / turn, asked)
  if level == 0 and asked == 0 then return stop() end
  local shines = level * (now and stay or 1) + beat
  PropertySet(AgentGetTransientProperties("Jesse"), glow, shines)
  AgentSetProperty(light, "EnvLight - Intensity", 3 * shines)
  AgentSetProperty(light, "EnvLight - Radius", now and wide or near)
  AgentSetWorldPos(light, now and Vector(unpack(middle)) or AgentGetWorldPos("Jesse", hand))
end))

local scene = "env_wonderlandSpire_escape_cs_%s.chore"
-- Jesse raises the pickaxe in the first scene and puts it away in the second one.
scenes.starts({ [scene:format("destroyShit_3")] = 2.9, [scene:format("buildShit_1")] = 0.35 }, "gauntlet_power",
  function(id, chore, second)
    if not scenes.reach(id, chore, second) then return end
    if second > 1 then
      start()
      sound("gauntlet_glow_start")
    elseif on then
      asked = 0
      sound("gauntlet_glow_stop")
    end
  end)
