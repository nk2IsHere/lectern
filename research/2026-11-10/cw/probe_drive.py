"""probe_drive.py <cw.json>: CaveWonders' drive (cw_drive.py's output) with
a read-only probe put before its first step's code, on stdout. The probe
notes the step's frame (S2CW_F0, for waits relative to it) and emits, as
`probe` events in the exe (H.emit) or `PROBE` prints in the port: every
call of the crafting table's rollover and mouse-move handlers with the
cursor and the agent; the crafting highlight's visibility and the cursor's
pick in crafting; the chored movement's controller every 15 frames from
F0 + 640 to F0 + 1300 with Jesse's place; the reticle's screen place and
its pan cameras' angles every 5 frames from F0 + 720 to 1100; the scene
camera every other frame from F0 + 1080 to 1100; and every agent whose name holds "gauntlet"
at F0 + 7650 to 7670."""
import json, sys

PROBE = (
 'S2CW_F0 = GetFrameNumber() '
 'local hok, hh = pcall(function() return H end) '
 'PRB_E = function(s) if hok and hh then hh.emit({type = "probe", s = s}) else print("PROBE " .. s) end end '
 'local function cur() local p = CursorGetPos() return p and (p.x .. "," .. p.y) or "nil" end '
 'local function wrap(n) local f = rawget(_G, n) if not f then PRB_E("missing " .. n) return end '
 '_G[n] = function(e, ...) local an = "-" if type(e) == "table" and e.agent then an = AgentGetName(e.agent) end '
 'PRB_E((GetFrameNumber() - S2CW_F0) .. " " .. n .. " " .. tostring(an) .. " cur=" .. cur() .. " sel=" .. tostring(Input_IsCursorSelectionEnabled())) return f(e, ...) end end '
 'wrap("Crafting_OnRollOn") wrap("Crafting_OnRollOff") wrap("Crafting_MouseMove") '
 'PRB_H = "" '
 'Callback_OnPostUpdate:Add(function() local r = GetFrameNumber() - S2CW_F0 '
 'if Game_GetMode() == eModeCrafting then local h = AgentFind("ui_craftingHighlight") local st = h and tostring(AgentIsHidden(h)) or "nil" '
 'local a = CursorGetAgent and CursorGetAgent() local s = st .. " pick=" .. tostring(a and AgentGetName(a)) .. " cur=" .. cur() '
 'if s ~= PRB_H then PRB_H = s PRB_E(r .. " crafting highlightHidden=" .. s) end end '
 'if r >= 640 and r <= 1300 and r % 15 == 0 then local c = ChoredMovement_GetController() local p = AgentGetWorldPos("Jesse") '
 'PRB_E(r .. " walk t=" .. tostring(c and ControllerGetTime(c)) .. " paused=" .. tostring(c and ControllerIsPaused(c)) .. " pathing=" .. tostring(ChoredMovement_IsPathing()) .. " nav=" .. tostring(Navigate_IsEnabled()) .. " mode=" .. tostring(Game_GetMode() and Game_GetMode().name) .. " jesse=" .. p.x .. "," .. p.y .. "," .. p.z) end '
 'if r >= 720 and r <= 1100 and r % 5 == 0 then local rp = ReticleController_GetScreenPos() local v = AgentFind("cam_chored_move_reticleV") local h = AgentFind("cam_chored_move_reticleH") '
 'local function rot(a) if not a then return "nil" end local q = AgentGetWorldRot(a) return q.x .. "," .. q.y end '
 'PRB_E(r .. " reticle " .. rp.x .. "," .. rp.y .. " camV=" .. rot(v) .. " camH=" .. rot(h)) end '
 'if r >= 1080 and r <= 1100 and r % 2 == 0 then local c = SceneGetCamera(AgentGetScene(Game_GetPlayer())) if c then local p = AgentGetWorldPos(c) local q = AgentGetWorldRot(c) '
 'PRB_E(r .. " camera " .. AgentGetName(c) .. " fov=" .. tostring(CameraGetFOV(c)) .. " pos=" .. p.x .. "," .. p.y .. "," .. p.z .. " rot=" .. q.x .. "," .. q.y .. "," .. q.z) end end '
 'if r >= 7650 and r <= 7670 and r % 5 == 0 then for _, a in ipairs(SceneGetAgents(AgentGetScene(Game_GetPlayer()))) do local n = AgentGetName(a) '
 'if string.find(string.lower(n), "gauntlet") then local p = AgentGetWorldPos(a) local q = AgentGetWorldRot(a) '
 'PRB_E(r .. " agent " .. n .. " hidden=" .. tostring(AgentIsHidden(a)) .. " pos=" .. p.x .. "," .. p.y .. "," .. p.z .. " rot=" .. q.x .. "," .. q.y .. "," .. q.z) end end end '
 'end) ')
steps = json.load(open(sys.argv[1]))
steps[0]['do'] = PROBE + steps[0]['do']
print(json.dumps(steps, indent=1))
