# Check, over every S1 skeleton bone, whether mAnimTranslationScale == mGlobalTranslationScale * mLocalTranslationScale.
import sys
from multiprocessing import Pool
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, skl_s1
def one(n):
    ok = bad = 0; ex = None
    for e in skl_s1.parse_skl(data=cli.cat('s1', n)):
        p = tuple(g*l for g, l in zip(e['globalTransScale'], e['localTransScale']))
        if max(abs(a - b) for a, b in zip(p, e['animTransScale'])) < 1e-4: ok += 1
        else: bad += 1; ex = ex or (n, e['globalTransScale'], e['localTransScale'], e['animTransScale'])
    return ok, bad, ex
if __name__ == '__main__':
    with Pool(10) as p: rs = p.map(one, cli.names('s1', 'skl'))
    print('bones with ats == gts*lts:', sum(r[0] for r in rs), ' not:', sum(r[1] for r in rs))
    for r in rs:
        if r[2]: print('  e.g.', r[2])
