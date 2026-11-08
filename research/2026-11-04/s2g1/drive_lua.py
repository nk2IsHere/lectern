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
# The next step's index is kept by the harness (H.keep), which outlives a
# scene swap's new Lua state as the session's drive script does; the
# engine's prefs don't carry it into the new state. Every 300 frames a
# `drive_hb` event shows the index and whether the step's condition holds,
# and a failing condition or step is an event, not only a harness.log line.
print(('if not rawget(_G, "S2G1_DRV") then S2G1_DRV = {%s} end '
       'local di = (H.kept("drive step") or 0) + 1 local st = S2G1_DRV[di] '
       'local ok, on = true, false if st then ok, on = pcall(st.at) end '
       'if GetFrameNumber() %% 300 == 0 then H.emit({type = "drive_hb", step = di - 1, '
       'on = ok and on and true or false, err = not ok and tostring(on) or nil}) end '
       'if not ok and S2G1_DE ~= tostring(on) then S2G1_DE = tostring(on) '
       'H.emit({type = "drive_error", step = di, error = S2G1_DE}) end '
       'if ok and on then H.keep("drive step", di) '
       'H.emit({type = "drive", step = di}) local rok, re = pcall(st.run) '
       'if not rok then H.emit({type = "drive_error", step = di, error = tostring(re)}) end end')
      % ', '.join(parts) if steps else '')
