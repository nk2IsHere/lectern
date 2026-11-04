"""drive_lua.py <drive.json>: the drive script (mcsm_game input/
drive_script.dart) as one line of harness `every` code: after each frame
the next step's condition is tested and, when it holds, its code runs, as
the port's DriveScript does after its frames."""
import json, sys

steps = json.load(open(sys.argv[1])) if len(sys.argv) > 1 and sys.argv[1] else []
for s in steps:
    # The harness takes `every code='...'`: the steps quote with ".
    assert "'" not in s.get('at', '') + s.get('do', ''), 'use " in drive steps'
parts = []
for s in steps:
    at = s.get('at', 'true')
    run = s.get('do', '')
    parts.append('{at = function() return %s end, run = function() %s end}' % (at, run))
# The next step's index lives in the engine's prefs (never saved), which
# outlive a scene swap's new Lua state, as the session's drive script does;
# newgame-branch.txt sets it to 0 at the start.
print(('if not rawget(_G, "S2G1_DRV") then S2G1_DRV = {%s} '
       'S2G1_DI = (GetPreferences()["mcsm drive step"] or 0) + 1 end '
       'local st = S2G1_DRV[S2G1_DI] if st and st.at() then S2G1_DI = S2G1_DI + 1 '
       'GetPreferences()["mcsm drive step"] = S2G1_DI - 1 '
       'H.emit({type = "drive", step = S2G1_DI - 1}) st.run() end') % ', '.join(parts)
      if steps else '')
