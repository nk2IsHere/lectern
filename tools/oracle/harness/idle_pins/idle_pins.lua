-- Harness `every` code (both seasons): after the frame chore PIN_AT first
-- plays on an agent of an active scene, each agent's WalkAnimator idle
-- controller: its time then, and its time scale from its advance over the
-- next PIN_FRAMES frames at PIN_DT, frame by frame across loops (no engine
-- function answers a scale;
-- `changed` when the agent's idle was replaced meanwhile).
-- MCSM_PINS is then the port's `idlePins` (mcsm_game walk/idle_pins.dart).
-- One line per statement; no comments past this header (the runner drops
-- lines starting with "--" and joins the rest).
if not rawget(_G, "MCSM_PINS") then
local at = string.lower("${PIN_AT}")
if not MCSM_PIN_ROWS then
local seen = false
for _, r in ipairs(H.chores()) do if r.name and string.lower(r.name) == at then seen = true break end end
if seen then
MCSM_PIN_ROWS = {} MCSM_PIN_LEFT = ${PIN_FRAMES} MCSM_PIN_FRAME = GetFrameNumber()
for _, s in ipairs(SceneGetActiveSceneNames(true) or {}) do
for _, n in ipairs(SceneGetAgentNames(s) or {}) do
local a = rawget(_G, "AgentFindInScene") and AgentFindInScene(n, s) or AgentFind(n)
local c = a and AgentGetWalkAnimatorIdleController(a)
if c then MCSM_PIN_ROWS[#MCSM_PIN_ROWS + 1] = {a = a, c = c, agent = n, scene = s, time = ControllerGetTime(c), last = ControllerGetTime(c), sum = 0, length = ControllerGetLength(c), playing = ControllerIsPlaying(c)} end
end
end
H.emit({type = "idle_pins_at", at = "${PIN_AT}", count = #MCSM_PIN_ROWS})
end
else
MCSM_PIN_LEFT = MCSM_PIN_LEFT - 1
for _, r in ipairs(MCSM_PIN_ROWS) do
local t = ControllerGetTime(r.c)
local d = t - r.last
if d < 0 and r.length and r.length > 0 then d = d + r.length end
r.sum = r.sum + d r.last = t
end
if MCSM_PIN_LEFT <= 0 then
local pins = {}
for _, r in ipairs(MCSM_PIN_ROWS) do
local d = r.sum
local p = {agent = r.agent, scene = r.scene, time = r.time, length = r.length, playing = r.playing}
if AgentGetWalkAnimatorIdleController(r.a) ~= r.c then p.changed = true elseif d > 0 then p.scale = d / (${PIN_FRAMES} * ${PIN_DT}) end
pins[#pins + 1] = p
end
MCSM_PINS = {at = "${PIN_AT}", frame = MCSM_PIN_FRAME, pins = pins}
H.emit({type = "idle_pins", at = "${PIN_AT}", count = #pins})
end
end
end
