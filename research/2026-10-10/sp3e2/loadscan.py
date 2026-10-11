"""Score functions in the full GameApp.exe listing by the set of [reg + disp] memory displacements they
READ (any operand position), to locate consumers of a struct. Functions are split at int3 padding.
Usage: loadscan.py <disp,disp,...> [min_hits]"""
import re, sys
LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
want = [int(x, 16) for x in sys.argv[1].split(',')]
minhits = int(sys.argv[2]) if len(sys.argv) > 2 else len(want)
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
ld = re.compile(r'\[e(?:ax|bx|cx|dx|si|di) \+ (0x[0-9a-f]+)\]')
cur, seen, prev_int3, res = None, set(), True, []
def flush():
    if cur is not None:
        hits = [w for w in want if w in seen]
        if len(hits) >= minhits: res.append((len(hits), cur, hits))
with open(LST) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16); ins = m.group(2)
        if ins.startswith('int3'): prev_int3 = True; continue
        if prev_int3: flush(); cur, seen = a, set(); prev_int3 = False
        for mm in ld.finditer(ins): seen.add(int(mm.group(1), 16))
flush()
res.sort(reverse=True)
for n, a, hits in res[:30]: print('%x %d %s' % (a, n, ' '.join(hex(h) for h in hits)))
