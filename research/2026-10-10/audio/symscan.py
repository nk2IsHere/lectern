"""Build symbol tables (event GUID symbols from bank EVTB chunks, file-name symbols from an ls
listing) and scan Telltale files for 8-byte matches.
Usage: python3 -I symscan.py <bankdir> <ls.txt> <file> [file...]"""
import sys, os, struct, pickle
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fevriff
from ttmeta import crc64
bankdir, lsfile = sys.argv[1], sys.argv[2]
cache = os.path.join(os.path.dirname(lsfile), 'symcache-' + os.path.basename(bankdir) + '.pkl')
if os.path.exists(cache):
    syms = pickle.load(open(cache, 'rb'))
else:
    syms = {}
    for fn in sorted(os.listdir(bankdir)):
        with open(os.path.join(bankdir, fn), 'rb') as f:
            f.seek(0, 2); n = f.tell(); f.seek(4); rs = struct.unpack('<I', f.read(4))[0]
            out = []
            fevriff.walk(f, 12, min(n, rs + 8), ['R'], out, 1, True)
            for p, o, s, d in out:
                if p.endswith('LIST(EVNT)/EVTB'):
                    f.seek(o + 8); g = f.read(16)
                    d1, d2, d3 = struct.unpack('<IHH', g[:8])
                    gs = '{%08x-%04x-%04x-%s-%s}' % (d1, d2, d3, g[8:10].hex(), g[10:16].hex())
                    syms[crc64(gs)] = 'event %s in %s' % (gs, fn)
    for line in open(lsfile):
        name = line.split('\t')[0]
        if name.rsplit('.', 1)[-1] in ('ambience', 'wav', 'bank', 'soundeventbankmap', 'bankwavemap'):
            syms.setdefault(crc64(name), 'file ' + name)
    pickle.dump(syms, open(cache, 'wb'))
print('symbols', len(syms))
for fn in sys.argv[3:]:
    b = open(fn, 'rb').read()
    hits = []
    for i in range(0, len(b) - 7):
        v = struct.unpack_from('<Q', b, i)[0]
        if v in syms:
            hits.append((i, syms[v]))
    print('==', os.path.basename(fn), len(hits), 'hits')
    for i, s in hits[:40]:
        print('   @%#x %s | prev8=%s' % (i, s, b[max(0, i-8):i].hex()))
