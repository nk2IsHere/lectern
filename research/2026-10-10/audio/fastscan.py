"""Scan many files for 8-byte symbols from the decoded FMOD strings table (crc64 of '{guid}'
and of the path without 'event:' etc.). Usage: python3 -I fastscan.py <strings.tsv> <dir> [dir...]"""
import sys, os
from collections import Counter, defaultdict
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ttmeta import crc64
syms = {}
for line in open(sys.argv[1]):
    i, g, s = line.rstrip('\n').split('\t')
    syms[crc64(g).to_bytes(8, 'little')] = ('guid', s)
    if ':' in s:
        syms[crc64(s.split(':', 1)[1]).to_bytes(8, 'little')] = ('name', s)
    syms[crc64(s).to_bytes(8, 'little')] = ('fullpath', s)
kinds = Counter(); byfile = defaultdict(set); paths = Counter()
for d in sys.argv[2:]:
    for fn in os.listdir(d):
        b = open(os.path.join(d, fn), 'rb').read()
        for i in range(len(b) - 7):
            k = b[i:i+8]
            if k in syms:
                t, s = syms[k]
                kinds[(os.path.splitext(fn)[1], t, s.split(':')[0])] += 1
                byfile[s].add(fn)
                paths[s] += 1
print('hits by (ext, symbolkind, pathkind):')
for k, v in kinds.most_common(): print('  ', k, v)
for s in [p for p in paths if p.startswith('event:/Langs') or p.startswith('snapshot:/')][:12]:
    print('  ', s, paths[s], sorted(byfile[s])[:4])
