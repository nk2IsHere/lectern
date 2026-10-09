"""Collect EVTB GUIDs from banks and test Telltale symbol hypotheses.
Usage: python3 -I evguids.py <symbol_hex,...> <bank> [bank...]"""
import sys, struct, os, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fevriff
from ttmeta import crc64
targets = set(int(x, 16) for x in sys.argv[1].split(','))
def guid_str(g):
    d1, d2, d3 = struct.unpack('<IHH', g[:8])
    return '%08x-%04x-%04x-%s-%s' % (d1, d2, d3, g[8:10].hex(), g[10:16].hex())
found = {}
total = 0
for bank in sys.argv[2:]:
    with open(bank, 'rb') as f:
        f.seek(0, 2); n = f.tell(); out = []
        h = f.seek(4); rs = struct.unpack('<I', f.read(4))[0]
        fevriff.walk(f, 12, min(n, rs + 8), ['R'], out, 1, True)
        for p, o, s, d in out:
            if p.endswith('LIST(EVNT)/EVTB'):
                f.seek(o + 8); b = f.read(s)
                g = guid_str(b[0:16])
                total += 1
                for form in (g, '{%s}' % g, 'event:/' + g, '{%s}' % g.upper(), g.upper()):
                    for lower in (True, False):
                        c = crc64(form, lower)
                        if c in targets:
                            found.setdefault(c, []).append((os.path.basename(bank), form, lower))
print('event GUIDs scanned', total)
for t in targets:
    print('%016x' % t, found.get(t, 'no match'))
