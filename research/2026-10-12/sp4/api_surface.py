"""Engine C functions (names in the exe's Lua registration table) read as globals by
a set of scripts, split into main-chunk (module load time) and anywhere.

usage: python3 -I api_surface.py <reg_table.tsv> <lua dir> <closure.txt from module_closure.py>
"""
import sys, os
from collections import Counter
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "lua"))
import luac52 as L

reg_path, d, closure = sys.argv[1:4]
reg = {l.split("\t")[0] for l in open(reg_path)}
files = [l.split()[0] for l in open(closure) if l.strip() and not l.startswith("TOTAL")]
main_reads, all_reads = Counter(), Counter()
defined = set()
for fn_name in files:
    f = L.load_chunk(open(os.path.join(d, fn_name), "rb").read())
    for fn in L.walk(f):
        env = L.env_upvals(fn)
        for ins in fn.code:
            op, a, b, c, bx, sbx = L.dec(ins)
            n = L.OPNAMES[op]
            if n == "GETTABUP" and b in env:
                k = L.kstr(fn, c)
                if k:
                    all_reads[k] += 1
                    if fn.parent is None:
                        main_reads[k] += 1
            elif n == "SETTABUP" and a in env:
                k = L.kstr(fn, b)
                if k:
                    defined.add(k)
eng_all = {k for k in all_reads if k in reg and k not in defined}
eng_main = {k for k in main_reads if k in reg and k not in defined}
overridden = {k for k in all_reads if k in reg and k in defined}
print("files", len(files))
print("engine functions referenced anywhere:", len(eng_all))
print("engine functions referenced by main chunks (load time):", len(eng_main))
print("  ", sorted(eng_main))
print("engine names also (re)defined by these scripts (script wrappers):", sorted(overridden))
