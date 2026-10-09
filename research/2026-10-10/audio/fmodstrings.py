"""Decode the STDT chunk of an FMOD Studio 1.x *.strings.bank (research; layout inferred
from our own files). Usage: python3 -I fmodstrings.py <strings.bank> [--dump N]"""
import sys, struct, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fevriff

def guid_str(g):
    d1, d2, d3 = struct.unpack('<IHH', g[:8])
    return '{%08x-%04x-%04x-%s-%s}' % (d1, d2, d3, g[8:10].hex(), g[10:16].hex())

def load(fn):
    with open(fn, 'rb') as f:
        f.seek(0, 2); n = f.tell(); out = []
        fevriff.walk(f, 12, n, ['R'], out, 1, True)
        stdt = [(o, s) for p, o, s, d in out if p.endswith('/STDT')][0]
        f.seek(stdt[0] + 8); body = f.read(stdt[1])
    return body

def decode(body, pool_off):
    W = lambda u, k: struct.unpack_from('<I', body, 8 + u * 8 + k * 4)[0]
    def label(off):
        e = body.index(b'\0', pool_off + off)
        return body[pool_off + off:e].decode('latin1')
    res = {}
    maxu = [0]
    def walk(u, prefix):
        maxu[0] = max(maxu[0], u)
        a, b = W(u, 0), W(u, 1)
        lab = '' if (a & 0xFFFFFF) == 0xFFFFFF else label(a & 0xFFFFFF)
        n, x = b >> 24, b & 0xFFFFFF
        s = prefix + lab
        if n == 0:
            res[x] = s
        else:
            for c in range(x, x + n):
                walk(c, s)
    walk(0, '')
    return res, maxu[0]

if __name__ == '__main__':
    body = load(sys.argv[1])
    print('STDT size', len(body), 'w0', struct.unpack_from('<I', body, 0)[0], 'w1', struct.unpack_from('<I', body, 4)[0])
    # pool = first occurrence of the root's first label; find via the 'b'/'e' + NUL heuristics
    root_first = struct.unpack_from('<I', body, 16)[0]
    # scan for the pool: it begins with label at offset 0 = first child label
    ch = chr(root_first >> 24)
    cands = [i for i in range(0, len(body) - 2) if body[i] == ord(ch) and body[i+1] in (0,) + tuple(range(32, 127))]
    res = None
    for pool_off in cands[::-1]:
        try:
            r, maxu = decode(body, pool_off)
        except Exception:
            continue
        if all(v.startswith(('bus:/', 'event:/', 'snapshot:/', 'vca:/', 'bank:/')) for v in r.values()):
            res = (pool_off, r, maxu); break
    pool_off, r, maxu = res
    tree_end = 8 + (maxu + 1) * 8
    n = len(r)
    print('pool at', pool_off, 'tree units', maxu + 1, 'tree end', tree_end, 'strings', n,
          'max index', max(r))
    # GUID table guess: between tree_end and pool_off-4
    gsz = pool_off - 4 - tree_end
    print('gap tree_end..pool-4 =', gsz, 'bytes =', gsz / 16, 'x16; u32 before pool =', struct.unpack_from('<I', body, pool_off - 4)[0])
    gcount = len(r); guids = [body[tree_end + 4 + 16 * i: tree_end + 20 + 16 * i] for i in range(gcount)]
    kinds = {}
    for i, s in r.items():
        kinds[s.split(':/')[0]] = kinds.get(s.split(':/')[0], 0) + 1
    print('kinds', kinds)
    pool_end = pool_off + struct.unpack_from('<I', body, pool_off - 4)[0]
    print('pool end?', pool_end, 'remaining', len(body) - pool_end)
    dump = int(sys.argv[sys.argv.index('--dump') + 1]) if '--dump' in sys.argv else 0
    for i in sorted(r)[:dump]:
        print(i, guid_str(guids[i]) if i < len(guids) else '-', r[i])
    if '--all' in sys.argv:
        with open(sys.argv[sys.argv.index('--all') + 1], 'w') as o:
            for i in sorted(r):
                o.write('%d\t%s\t%s\n' % (i, guid_str(guids[i]) if i < len(guids) else '-', r[i]))
