"""For a static-initializer xref of a key string, find the global it constructs (first
'mov ecx, 0x...' / 'mov dword ptr [0x...]' after the push), then list code xrefs to that global.
usage: python3 -I keyglob.py <init-xref-hex>..."""
import re, subprocess, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3e2')
import dis as D
LST = D.LST
def glob_of(a):
    n = 0
    for addr, ins in D.lines(a):
        m = re.match(r'mov ecx, (0x[0-9a-f]{6,})$', ins)
        if m: return int(m.group(1), 16)
        n += 1
        if n > 12: return None
def xrefs(g):
    r = subprocess.run(['grep', '-E', '0x%x\\b' % g, LST], capture_output=True, text=True).stdout
    return [l.split(':', 1)[0].strip() for l in r.splitlines()]
for a in sys.argv[1:]:
    a = int(a, 16)
    g = glob_of(a)
    xs = xrefs(g) if g else []
    xs = [x for x in xs if int(x, 16) < 0xc00000]
    print('%x -> glob %s xrefs(%d)= %s' % (a, hex(g) if g else None, len(xs), ' '.join(xs[:40])))
