# Sweep every S1 skeleton: translation-scale vectors (expect all (1,1,1)), zero-length bones (|mLocalPos| <= 1e-6),
# and bones in the ambiguous band 1e-6 < L < 1e-3.
import sys, collections
from multiprocessing import Pool
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, skl_s1, vlen
def one(n):
    try: ents = skl_s1.parse_skl(data=cli.cat('s1', n))
    except Exception as e: return n, None
    ts = collections.Counter(); z = 0; small = 0; tot = len(ents)
    for e in ents:
        for k in ('globalTransScale', 'localTransScale', 'animTransScale'): ts[(k, tuple(round(c, 6) for c in e[k]))] += 1
        L = vlen(e['localPos'])
        if L <= 1e-6: z += 1
        elif L < 1e-3: small += 1
    return n, (ts, z, small, tot)
if __name__ == '__main__':
    names = cli.names('s1', 'skl'); agg = collections.Counter(); zfiles = []; fails = 0; nb = 0; nz = 0; ns = 0
    with Pool(10) as p:
        for n, r in p.imap_unordered(one, names):
            if r is None: fails += 1; continue
            ts, z, small, tot = r; agg.update(ts); nb += tot; nz += z; ns += small
            if z: zfiles.append((n, z, tot))
    print('skeletons', len(names), 'parse fails', fails, 'bones', nb)
    for k, v in agg.most_common(): print('  ', v, k)
    print('zero-length bones (|mLocalPos| <= 1e-6):', nz, 'in', len(zfiles), 'skeletons; bones with 1e-6 < L < 1e-3:', ns)
    for z in sorted(zfiles)[:40]: print('  ', z)
