"""Score functions in the full GameApp.exe listing by the set of [reg + disp] float-store displacements
they contain, to locate effect-parameter-buffer fill code. Functions are split at int3 padding.
Usage: storescan.py <full_text.asm> <disp,disp,...> [min_hits]"""
import re, sys
want = [int(x, 16) for x in sys.argv[2].split(',')]
minhits = int(sys.argv[3]) if len(sys.argv) > 3 else len(want)
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
st = re.compile(r'(?:movss|mov|movd|fstp)\s+dword ptr \[e\w\w \+ (0x[0-9a-f]+)\], ')
cur, seen, prev_int3 = None, set(), True
res = []
def flush():
    if cur is not None:
        hits = [w for w in want if w in seen]
        if len(hits) >= minhits: res.append((len(hits), cur, hits))
with open(sys.argv[1]) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16); ins = m.group(2)
        if ins.startswith('int3'):
            prev_int3 = True; continue
        if prev_int3:
            flush(); cur, seen = a, set(); prev_int3 = False
        mm = st.search(ins)
        if mm: seen.add(int(mm.group(1), 16))
flush()
res.sort(reverse=True)
for n, a, hits in res[:40]: print('%x %d %s' % (a, n, ' '.join(hex(h) for h in hits)))
