"""genall.py <ref dir> <out dir> <crc_use.json>: gen_surface.py over every material, with what it could not do."""
import collections, glob, json, os, sys
sys.setrecursionlimit(100000)
import gen_surface as g
ref, out, use = sys.argv[1:4]
use = dict(json.load(open(use)))
ok, bad, weight, example = {}, collections.Counter(), collections.Counter(), {}
os.makedirs(out, exist_ok=True)
for f in sorted(glob.glob(ref + '/*.txt')):
    c = os.path.basename(f)[:-4]
    t = open(f).read().split('\n', 1)[1]
    try:
        g._memo.clear()
        ok[c] = g.generate(t)
        open(f'{out}/{c}.glsl', 'w').write(ok[c])
    except Exception as e:
        k = ' '.join(str(e).split()[:3]) if isinstance(e, g.Bail) else f'{type(e).__name__} {str(e)[:40]}'
        bad[k] += 1; weight[k] += use.get(c, 0); example.setdefault(k, c)
total = sum(use.values()); got = sum(use.get(c, 0) for c in ok)
print(f'{len(ok)} of {len(ok) + sum(bad.values())} materials, {len(set(ok.values()))} distinct; Ep201 {got} of {total} ({100 * got / total:.2f}%)')
for k, v in bad.most_common(): print(f'  {v} crcs, {weight[k]} uses: {k} e.g. {example[k]}')
