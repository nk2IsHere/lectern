"""Classify names called from dlog-embedded Lua snippets against the script-derived model.
usage: python3 -I dlog_classify.py <RN> <exe1> <exe2>"""
import sys, os, json, csv, re
PLAUSIBLE = re.compile(r"^[A-Z][a-z0-9]+[A-Z_][A-Za-z0-9_]*$")  # CamelCase/Prefix_ function-like names
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe_strings as X
from aggregate import STDLIB, COMPAT51, group_of
RN, E1, E2 = sys.argv[1:4]
rows = {r["name"]: r for r in json.load(open(os.path.join(RN, "lua-analysis", "allcopies", "engine_api_union.json")))}
summary = {}
allrows = []
for s, exe in (("s1", E1), ("s2", E2)):
    data, runs = X.load(exe)
    scan = json.load(open(os.path.join(RN, "lua-analysis", f"scan_{s}_all.json")))
    sdef = set()
    for f, d in scan.items():
        sdef |= set(d["writes"])
    dl = json.load(open(os.path.join(RN, "lua-analysis", f"dlog_lua_calls_{s}.json")))
    cats = Counter(); newapi = []
    for n, v in dl["calls"].items():
        known = (n in rows and rows[n][f"cat_{s}"]) or n in sdef
        if not known and not PLAUSIBLE.match(n):
            cats["filtered_noise_not_camelcase"] += 1
            continue
        r = rows.get(n)
        c = r[f"cat_{s}"] if r and r[f"cat_{s}"] else None
        if c is None:
            if n in sdef:
                c = "script_defined"
            elif n in STDLIB or n in COMPAT51:
                c = "stdlib"
            else:
                cl = X.classify(n, data, runs)
                c = "dlog_only_engine_c_confirmed" if cl in ("exact", "nulbounded") else "dlog_only_unresolved"
                if c == "dlog_only_engine_c_confirmed":
                    newapi.append(n)
        cats[c] += 1
        allrows.append([s, n, v["count"], v["dlogs"], c, group_of(n)])
    summary[s] = {"distinct_callees": len(dl["calls"]), "by_cat": dict(cats), "dlog_only_engine_api": sorted(newapi),
                  "dlogs": dl["dlogs"], "dlogs_with_lua": dl["dlogs_with_snippets"]}
w = csv.writer(open(os.path.join(RN, "lua-analysis", "dlog_lua_calls_classified.csv"), "w", newline=""))
w.writerow(["season", "name", "count", "dlogs", "category", "group"])
w.writerows(allrows)
json.dump(summary, open(os.path.join(RN, "lua-analysis", "dlog_lua_calls_summary.json"), "w"), indent=1)
print(json.dumps(summary, indent=1))
