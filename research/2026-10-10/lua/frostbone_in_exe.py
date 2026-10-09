"""How many frostbone25-documented Lua function names exist as exact strings in each exe,
and how many of those are called by MCSM scripts. usage: python3 -I frostbone_in_exe.py <RN> <frost repo> <exe1> <exe2>"""
import sys, os, re, json, csv
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe_strings as X
RN, FROST, E1, E2 = sys.argv[1:5]
names = [m.group(1) for ln in open(os.path.join(FROST, "LuaFunctions.txt"), encoding="utf-8", errors="replace")
         for m in [re.match(r"^\[([A-Za-z_][A-Za-z0-9_]*)\]\s*$", ln)] if m]
names = sorted(set(names))
rows = json.load(open(os.path.join(RN, "lua-analysis", "engine_api_union.json")))
used = {r["name"] for r in rows if r["cat_union"] in ("engine_c_confirmed", "engine_c_wrapped")}
out = {}
w = csv.writer(open(os.path.join(RN, "lua-analysis", "frostbone25_names_vs_exe.csv"), "w", newline=""))
w.writerow(["name", "exe_s1", "exe_s2", "called_by_mcsm_scripts"])
res = {}
ex = {"s1": X.load(E1), "s2": X.load(E2)}
for n in names:
    c1 = X.classify(n, *ex["s1"]) or "absent"
    c2 = X.classify(n, *ex["s2"]) or "absent"
    res[n] = (c1, c2)
    w.writerow([n, c1, c2, n in used])
ok = lambda c: c in ("exact", "nulbounded")
s1 = {n for n, (a, b) in res.items() if ok(a)}
s2 = {n for n, (a, b) in res.items() if ok(b)}
summ = {"frost_names": len(names), "in_s1_exe": len(s1), "in_s2_exe": len(s2), "in_either": len(s1 | s2),
        "in_either_and_called": len((s1 | s2) & used), "in_either_not_called": len((s1 | s2) - used)}
json.dump(summ, open(os.path.join(RN, "lua-analysis", "frostbone25_vs_exe_summary.json"), "w"), indent=1)
print(summ)
