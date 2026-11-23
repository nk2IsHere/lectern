"""seqcmp.py <exe events> <port events> [anchor chore]: lines (by language id) and scene chores (env_/adv_/bg_/amb_/use_,
lower-cased) in order on both sides, the exe's cut at the port's end; frames aligned on the anchor's first start."""
import json, sys, difflib
X, P = sys.argv[1], sys.argv[2]
def load(path, exe):
    ev = []
    for l in open(path):
        e = json.loads(l)
        f = e['frame'] if exe else round(e['t'] * 30)
        if e.get('type') == 'line_start':
            ev.append((f, 'L', str(e.get('langres') if exe else e.get('id')), e.get('text', '')[:60]))
        elif e.get('type') == 'chore_start':
            n = e.get('file', '').lower()
            if n.startswith(('env_', 'adv_', 'bg_')) and '_cam' not in n and 'cam_' not in n:
                ev.append((f, 'C', n, ''))
    return ev
x, p = load(X, True), load(P, False)
anchor = sys.argv[3].lower() if len(sys.argv) > 3 else next(e[2] for e in x if e[1] == 'C' and e[2].startswith('env_'))
fx = next(e[0] for e in x if e[2] == anchor); fp = next(e[0] for e in p if e[2] == anchor)
x = [(f - fx,) + e[1:] for (f, *r) in x for e in [(f, *r)] if f >= fx]
p = [(f - fp,) + e[1:] for (f, *r) in p for e in [(f, *r)] if f >= fp]
end = p[-1][0]
x = [e for e in x if e[0] <= end + 30]
for kind in ('L', 'C'):
    a = [e for e in x if e[1] == kind]; b = [e for e in p if e[1] == kind]
    sm = difflib.SequenceMatcher(a=[e[2] for e in a], b=[e[2] for e in b], autojunk=False)
    same = sum(bl.size for bl in sm.get_matching_blocks())
    dts = []
    for bl in sm.get_matching_blocks():
        for k in range(bl.size): dts.append(b[bl.b + k][0] - a[bl.a + k][0])
    print('%s exe %d port %d in order %d, frame diff max %d, nonzero %d' % ({'L': 'lines', 'C': 'chores'}[kind], len(a), len(b), same, max(map(abs, dts)) if dts else 0, sum(1 for d in dts if d)))
    for op, i1, i2, j1, j2 in sm.get_opcodes():
        if op != 'equal':
            print('  ', op, 'exe', [(e[0], e[2], e[3]) for e in a[i1:i2]][:8], 'port', [(e[0], e[2], e[3]) for e in b[j1:j2]][:8])
