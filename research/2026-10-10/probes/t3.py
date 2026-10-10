import sys, struct
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for path in sys.argv[2:]:
    season = 's1' if '/s1/' in path else 's2'
    c, base, ents, ns = open_tta(path, KEYS[season])
    print('==', path.split('/')[-1])
    for e in ents:
        d = c.read(base+e['off'], min(e['size'], 64))
        hdr = struct.unpack_from('<4sIIII', d, 0) if len(d)>=20 else d[:20]
        print(f"  {e['name']:50s} size={e['size']:7d} unk={e['unk']:6d} hdr={d[:4]} words={[hex(x) for x in struct.unpack_from('<IIII', d, 4)] if len(d)>=20 else ''}")
