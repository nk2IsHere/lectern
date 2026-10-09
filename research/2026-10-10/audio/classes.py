"""List MSV5/6 class table with names resolved via TTK versiondb names (reference data).
Usage: python3 -I classes.py <file> [grep]"""
import sys, os, json, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ttmeta import crc64, header
R = '/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/versiondb/'
names = {}
for p in glob.glob(R + 'minecraft-story-mode-*.vdb.json'):
    d = json.load(open(p))
    if isinstance(d, dict):
        for n, v in d.items():
            names.setdefault(crc64(n), (n, v))
    else:
        for e in d:
            names.setdefault(crc64(e['type']), (e['type'], e.get('crc32')))
b = open(sys.argv[1], 'rb').read()
h = header(b)
print(os.path.basename(sys.argv[1]), h['magic'], 'default', h['default'], 'debug', h['debug'], 'data@', hex(h['data']))
for c, v in h['classes']:
    n = names.get(c, ('?', None))
    if len(sys.argv) < 3 or sys.argv[2].lower() in n[0].lower():
        print('  %016x %08x %s%s' % (c, v, n[0], '' if n[1] is None or n[1] == v else ' (vdb ver %08x)' % n[1]))
