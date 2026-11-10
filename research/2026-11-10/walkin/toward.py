"""toward.py <x> <y> <z> [frames] > drive.json: a drive (as drive.py's) that
waits for the free walk, lets WAIT frames pass, then each frame holds the stick
toward the world point (x, y, z), solved through the camera's right and forward
vectors as DirectControl.lua maps the stick, for <frames> frames (default
300), recording Jesse (rec.lua) and printing `MODE <frame> <mode>` when the
game mode changes (a trigger's dialog takes over)."""
import json, os, sys

here = os.path.dirname(os.path.abspath(__file__))
rec = ' '.join(l.strip() for l in open(os.path.join(here, 'rec.lua'))
               if not l.strip().startswith('--'))
x, y, z = sys.argv[1:4]
n = int(sys.argv[4]) if len(sys.argv) > 4 else 300
wait = int(os.environ.get('WAIT', '120'))
steer = (
    'WI_STEER = function() %s '
    'local m = Game_GetMode and Game_GetMode() local mn = m and m.name or "nil" '
    'if mn ~= WI_MODE then WI_MODE = mn local s = "MODE " .. GetFrameNumber() .. " " .. tostring(mn) if H then H.emit({type = "w", s = s}) else print(s) end end '
    'if GetFrameNumber() >= WI_F0 + %d then DirectControl_SetJoystickDirection(Vector(0, 0, 0)) return end '
    'local a = AgentFind("Jesse") local cam = a and AgentGetCamera(a) if not cam then return end '
    'local p = AgentGetWorldPos(a) local dx, dz = %s - p.x, %s - p.z local l = math.sqrt(dx * dx + dz * dz) '
    'if l < 0.05 then DirectControl_SetJoystickDirection(Vector(0, 0, 0)) return end dx, dz = dx / l, dz / l '
    'local r = AgentGetRightVec(cam, true) local f = AgentGetForwardVec(cam, true) '
    'local det = r.x * f.z - r.z * f.x if math.abs(det) < 1e-6 then return end '
    'local sx = (dx * f.z - dz * f.x) / det local sy = (r.x * dz - r.z * dx) / det '
    'local sl = math.sqrt(sx * sx + sy * sy) DirectControl_SetJoystickDirection(Vector(sx / sl, sy / sl, 0)) end'
) % (rec, n, x, z)
steps = [
    {"at": "Navigate_IsEnabled and Navigate_IsEnabled() and GetFreewalkEnabled()",
     "do": "WI_F0 = GetFrameNumber() + %d" % wait},
    {"at": "GetFrameNumber() >= WI_F0", "do": steer + " Callback_OnPostUpdate:Add(WI_STEER)"},
    {"at": "GetFrameNumber() >= WI_F0 + %d" % (n + 30), "do": "Callback_OnPostUpdate:Remove(WI_STEER)"},
]
json.dump(steps, sys.stdout, indent=1)
