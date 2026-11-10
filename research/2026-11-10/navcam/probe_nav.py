"""probe_nav.py <drive.json> [cam] [from] [to] [every]: a drive (cw_drive.py's
or BeaconTown's) with a read-only NavCam probe put before its first step's
code, on stdout. The probe notes the step's frame (S2CW_F0) and emits, as
`probe` events in the exe (H.emit) or `PROBE` prints in the port:
every CameraSettle with the camera's world pose and NavCam times before and
after it; every ReticleCameraControl_Reset, _OnCameraChange and
_InitializeCamera call, and in the window every ReticleController_SetScreenPos
and AgentSetWorldPosFromLogicalScreenPos call; and from F0 + from to F0 + to
(every `every` frames after the first 60) the pan camera <cam>'s reticle
NavCams (pose, animation time, min, max, locked), its proxies, the reticle's
screen place, the scene camera and the player's NavCam target node."""
import json, sys

cam = sys.argv[2] if len(sys.argv) > 2 else 'cam_chored_move'
lo = int(sys.argv[3]) if len(sys.argv) > 3 else 700
hi = int(sys.argv[4]) if len(sys.argv) > 4 else 900
ev = int(sys.argv[5]) if len(sys.argv) > 5 else 5
obj = 'obj_' + cam[4:]
PROBE = (
 'S2CW_F0 = GetFrameNumber() '
 'local hok, hh = pcall(function() return H end) '
 'NCP = function(s) if hok and hh then hh.emit({type = "probe", s = s}) else print("PROBE " .. s) end end '
 'local function v3(p) if not p then return "nil" end return p.x .. "," .. p.y .. "," .. p.z end '
 'local function pose(a) if not a then return "nil" end return "p=" .. v3(AgentGetWorldPos(a)) .. " r=" .. v3(AgentGetWorldRot(a)) end '
 'local function nk(a, k) return tostring(AgentGetProperty(a, "NavCam - " .. k)) end '
 'NCN = function(a) if type(a) == "string" then a = AgentFind(a) end if not a then return "nil" end return AgentGetName(a) .. " " .. pose(a) .. " t=" .. nk(a, "Animation Time") .. " mn=" .. nk(a, "Animation Min Time") .. " mx=" .. nk(a, "Animation Max Time") .. " lk=" .. nk(a, "Locked") .. " tg=" .. nk(a, "Target Agent") end '
 'local function fr() return GetFrameNumber() - S2CW_F0 end '
 'local function wrap(n, f) local o = rawget(_G, n) if not o then NCP("missing " .. n) return end _G[n] = function(...) return f(o, ...) end end '
 'wrap("CameraSettle", function(o, c, ...) local b = NCN(c) local r = o(c, ...) NCP(fr() .. " settle n=" .. select("#", ...) .. " before " .. b .. " after " .. NCN(c)) return r end) '
 'wrap("ReticleCameraControl_Reset", function(o, ...) NCP(fr() .. " reset " .. tostring((...))) return o(...) end) '
 'wrap("ReticleCameraControl_OnCameraChange", function(o, n, ...) NCP(fr() .. " camchange " .. tostring(n)) return o(n, ...) end) '
 'wrap("ReticleCameraControl_InitializeCamera", function(o, c, ...) NCP(fr() .. " init " .. tostring(c and AgentGetName(c))) local r = o(c, ...) NCP(fr() .. " init done " .. tostring(c and AgentGetName(c))) return r end) '
 'wrap("ReticleController_SetScreenPos", function(o, x, y, ...) if fr() >= ' + str(lo) + ' and fr() <= ' + str(hi) + ' then NCP(fr() .. " setscreen " .. tostring(x) .. "," .. tostring(y)) end return o(x, y, ...) end) '
 'wrap("AgentSetWorldPosFromLogicalScreenPos", function(o, a, sp, d, c, ...) local r = o(a, sp, d, c, ...) local an = type(a) == "string" and a or (a and AgentGetName(a)) if string.find(an, "' + obj + '") and fr() >= ' + str(lo) + ' and fr() <= ' + str(hi) + ' then NCP(fr() .. " fromscreen " .. an .. " sp=" .. tostring(sp and sp.x) .. "," .. tostring(sp and sp.y) .. " d=" .. tostring(d) .. " via " .. tostring(c and AgentGetName(c)) .. " -> " .. v3(AgentGetWorldPos(a))) end return r end) '
 'Callback_OnPostUpdate:Add(function() local r = fr() '
 'if r >= ' + str(lo) + ' and r <= ' + str(hi) + ' and (r < ' + str(lo + 60) + ' or r % ' + str(ev) + ' == 0) then '
 'local rp = ReticleController_GetScreenPos() local c = SceneGetCamera(AgentGetScene(Game_GetPlayer())) '
 'local pl = Game_GetPlayer() local h = AgentFind("' + cam + '_reticleH") local nd = h and AgentGetProperty(h, "NavCam - Target Agent Node") '
 'NCP(r .. " frame reticle=" .. rp.x .. "," .. rp.y .. " scene=" .. tostring(c and AgentGetName(c)) .. " " .. pose(c) .. " player=" .. v3(AgentGetWorldPos(pl)) .. " node=" .. tostring(nd) .. " at " .. (nd and v3(AgentGetWorldPos(pl, nd)) or "-")) '
 'NCP(r .. " navH " .. NCN("' + cam + '_reticleH")) NCP(r .. " navV " .. NCN("' + cam + '_reticleV")) '
 'NCP(r .. " proxy H=" .. pose(AgentFind("' + obj + '_reticleProxyH")) .. " V=" .. pose(AgentFind("' + obj + '_reticleProxyV")) .. " P=" .. pose(AgentFind("' + obj + '_reticleProxyPlayer"))) '
 'end end) ')
steps = json.load(open(sys.argv[1]))
steps[0]['do'] = PROBE + steps[0]['do']
print(json.dumps(steps, indent=1))
