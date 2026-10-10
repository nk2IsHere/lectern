"""List the global functions called directly by a hand-picked set of script
functions (read from pseudo.py output) and classify each callee as engine C or
script-defined, using research/2026-10-10/lua/data/engine_api_union.csv.

usage: python3 -I path_calls.py <pseudo_dir> <spec.txt> [--csv out.csv]
spec.txt lines: <File.pseudo.lua> <function name as printed after '=== '>  [# comment]
Only names (no game text) are printed.
"""
import sys, os, re, csv
from collections import OrderedDict

HERE = os.path.dirname(os.path.abspath(__file__))
API = os.path.join(HERE, "..", "..", "lua", "data", "engine_api_union.csv")


def functions(path):
    cur, body, out = None, [], {}
    for ln in open(path, encoding="latin-1"):
        if ln.startswith("=== "):
            if cur:
                out[cur] = body
            m = re.match(r"=== (?:local )?([^(]+)\(", ln)
            cur, body = (m.group(1).strip() if m else ln.strip()), []
        elif cur:
            body.append(ln)
    if cur:
        out[cur] = body
    return out


def main():
    pdir, spec = sys.argv[1], sys.argv[2]
    out_csv = sys.argv[sys.argv.index("--csv") + 1] if "--csv" in sys.argv else None
    api = {r["name"]: r for r in csv.DictReader(open(API))}
    cache = {}
    calls = OrderedDict()
    for ln in open(spec):
        ln = ln.split("#")[0].strip()
        if not ln:
            continue
        fname, fn = ln.split(None, 1)
        if fname not in cache:
            cache[fname] = functions(os.path.join(pdir, fname))
        body = cache[fname].get(fn)
        if body is None:
            print("!! missing", fname, fn)
            continue
        text = "".join(body)
        text = re.sub(r'"[^"]*"', '""', text)
        for name in re.findall(r"(?<![\w.:])([A-Za-z_][A-Za-z0-9_]*)\s*\(", text):
            if name in ("function", "if", "for", "not", "and", "or", "return", "local", "pairs", "ipairs", "goto", "string", "table", "math"):
                continue
            calls.setdefault(name, []).append(f"{fname.split('.')[0]}:{fn}")
        for m in re.findall(r"(Callback_[A-Za-z0-9_]+):(Run|Add|Remove)", text):
            calls.setdefault(m[0] + ":" + m[1], []).append(f"{fname.split('.')[0]}:{fn}")
    rows = []
    for name, where in calls.items():
        r = api.get(name.split(":")[0])
        cat = r["cat_s1"] if r and r["cat_s1"] else ("callback" if name.startswith("Callback_") else "script/other")
        grp = r["group"] if r else ""
        rows.append((cat, grp, name, len(where), ";".join(sorted(set(where)))[:200]))
    rows.sort(key=lambda x: (not x[0].startswith("engine"), x[1], x[2]))
    for r in rows:
        print("\t".join(str(x) for x in r))
    if out_csv:
        w = csv.writer(open(out_csv, "w", newline=""))
        w.writerow(["category", "group", "name", "sites", "called_from"])
        w.writerows(rows)


if __name__ == "__main__":
    main()
