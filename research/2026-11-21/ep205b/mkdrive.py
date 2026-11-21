# mkdrive.py <base drive.json> <out.json> <lua prefix> [inject.lua...]: a drive (Ep205's: Ep202's with ../ep205/craft.lua)
# with more Lua run each time its first step is tested (every frame until the drive is installed, once it is):
# the prefix sets the pick's globals (S2B_WANT, S2B_HOLD, S2B_PEEK), the files add pick.lua, deflect.lua, swapprobe.lua.
# The harness passes the drive inside single quotes: the Lua must hold none (drive_lua.py refuses it).
import json, sys
d = json.load(open(sys.argv[1]))
inj = sys.argv[3] + ' ' + ' '.join(open(f).read() for f in sys.argv[4:])
inj = inj.replace('\n', ' ')
d[0]['at'] = '(function() local r = (' + d[0]['at'] + ') ' + inj + ' return r end)()'
json.dump(d, open(sys.argv[2], 'w'))
