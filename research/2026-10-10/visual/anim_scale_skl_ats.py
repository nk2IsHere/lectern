# List S1 skeletons whose bones carry a non-(1,1,1) mAnimTranslationScale, with the distinct vectors used.
import sys, collections
from multiprocessing import Pool
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, skl_s1
def one(n):
    ents = skl_s1.parse_skl(data=cli.cat('s1', n))
    v = collections.Counter(tuple(round(c, 4) for c in e['animTransScale']) for e in ents if any(abs(c-1) > 1e-6 for c in e['animTransScale']))
    nonuni = sum(c for k, c in v.items() if max(k) - min(k) > 1e-6)
    return n, len(ents), sum(v.values()), nonuni, v
if __name__ == '__main__':
    with Pool(10) as p: rs = p.map(one, cli.names('s1', 'skl'))
    rs = [r for r in rs if r[2]]
    print('skeletons with non-unit mAnimTranslationScale:', len(rs))
    for n, nb, k, nu, v in sorted(rs): print('  %-40s bones %3d nonunit %3d nonuniform %3d  %s' % (n, nb, k, nu, dict(v.most_common(3))))
