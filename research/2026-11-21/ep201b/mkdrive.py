"""mkdrive.py <out.json> <inject.lua>...: Ep202's drive (research/2026-11-19/ep202x; its JSON in
$MCSM_DATA/evidence/ep202x/drive/ep202.json) with the given Lua files run after its first step's test,
every frame (the step never holds, so its test runs each frame): the files guard what they install once
per Lua state. Lines are joined with spaces, so the files use block comments only; a byte over 127 becomes a Lua
decimal escape, as the drive runners take ASCII Lua only."""
import json, os, sys
data = os.environ.get('MCSM_DATA') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'data')
d = json.load(open(os.path.join(data, 'evidence', 'ep202x', 'drive', 'ep202.json')))
inj = ' '.join(open(f).read().replace('\n', ' ') for f in sys.argv[2:])
assert "'" not in inj, 'use " in drive Lua'
inj = ''.join(c if ord(c) < 128 else ''.join('\\%d' % b for b in c.encode()) for c in inj)
d[0]['at'] = '(function() local r = (' + d[0]['at'] + ') ' + inj + ' return r end)()'
json.dump(d, open(sys.argv[1], 'w'))
