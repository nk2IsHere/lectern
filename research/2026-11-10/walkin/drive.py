"""drive.py <plan> > drive.json: a drive script (mcsm_game input/drive_script.dart,
research/2026-11-04/s2g1/drive_lua.py for the exe) that waits for the free walk,
lets WAIT frames pass, records Jesse after every frame from then on (rec.lua, by
Callback_OnPostUpdate) and holds the plan's stick directions: lines
`<frames> <x> <y>` (DirectControl_SetJoystickDirection), `<frames> run|walk`
(AgentSetRunning; the plan's frames pass with the stick as it was)."""
import json, os, sys

here = os.path.dirname(os.path.abspath(__file__))
rec = ' '.join(l.strip() for l in open(os.path.join(here, 'rec.lua'))
               if not l.strip().startswith('--')).replace("'", '"')
wait = int(os.environ.get('WAIT', '300'))
steps = [
    {"at": "Navigate_IsEnabled and Navigate_IsEnabled() and GetFreewalkEnabled()",
     "do": "WI_F0 = GetFrameNumber() + %d" % wait},
    {"at": "GetFrameNumber() >= WI_F0",
     "do": "WI_REC = function() %s end Callback_OnPostUpdate:Add(WI_REC)" % rec},
]
at = 0
for line in open(sys.argv[1]):
    p = line.split()
    if not p or p[0].startswith('#'):
        continue
    n = int(p[0])
    if p[1] in ('run', 'walk'):
        do = 'AgentSetRunning("Jesse", %s)' % ('true' if p[1] == 'run' else 'false')
    else:
        do = 'DirectControl_SetJoystickDirection(Vector(%s, %s, 0))' % (p[1], p[2])
    steps.append({"at": "GetFrameNumber() >= WI_F0 + %d" % at, "do": do})
    at += n
steps.append({"at": "GetFrameNumber() >= WI_F0 + %d" % at, "do": "DirectControl_SetJoystickDirection(Vector(0, 0, 0))"})
json.dump(steps, sys.stdout, indent=1)
