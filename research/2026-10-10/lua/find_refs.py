import sys, json, re
scan = json.load(open(sys.argv[1]))
pat = re.compile(sys.argv[2], re.I)
for fname, d in sorted(scan.items()):
    hits = [s for s in d['strings'] if pat.search(s) and len(s) < 80]
    if hits:
        print(fname, d.get('archive'), hits)
