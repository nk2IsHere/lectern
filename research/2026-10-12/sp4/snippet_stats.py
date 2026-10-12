"""Opcode/size statistics of compiled dlog snippets (compile_snippets.lua output).
usage: python3 -I snippet_stats.py <dlog_snippets.dumps>"""
import sys, os, json
from collections import Counter
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "lua"))
import luac52 as L
data = open(sys.argv[1], "rb").read()
p = 0
ops = Counter(); sizes = Counter(); nfun = Counter(); per = {"script": [], "viscond": []}
while p < len(data):
    nl = data.index(b"\n", p)
    kind, ok, n = data[p:nl].decode().split()
    n = int(n); chunk = data[nl + 1:nl + 1 + n]; p = nl + 1 + n
    m = L.load_chunk(chunk)
    fs = list(L.walk(m))
    ni = sum(len(f.code) for f in fs)
    per[kind].append(ni)
    nfun[(kind, len(fs))] += 1
    for f in fs:
        for ins in f.code:
            ops[(kind, L.OPNAMES[ins & 0x3F])] += 1
for k, v in per.items():
    v.sort()
    if v:
        print(k, "count", len(v), "instr total", sum(v), "median", v[len(v)//2], "p95", v[int(len(v)*0.95)], "max", v[-1])
print("functions per snippet:", dict(nfun))
for k in ("script", "viscond"):
    print(k, "opcodes:", sorted({o: c for (kk, o), c in ops.items() if kk == k}.items(), key=lambda x: -x[1]))
