"""fn.py + sp4d/names.tsv + local extra names (x.tsv in this dir). usage: d.py <hex> [maxlines] [--to hex]"""
import sys, os
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-12/sp4')
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
import fn as F
for path in ('/Users/nk2/Desktop/mcsm/research/2026-10-12/sp4d/names.tsv', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'x.tsv')):
    if os.path.exists(path):
        for ln in open(path):
            parts = ln.rstrip('\n').split('\t')
            if len(parts) >= 2 and parts[1].startswith('0x'):
                F.known[int(parts[1], 16)] = parts[0]
F.main()
