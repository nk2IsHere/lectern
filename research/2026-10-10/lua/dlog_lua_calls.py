"""Scan .dlog files (streamed via `mcsm cat`, never written to disk) for embedded
Lua snippets: identifiers followed by '(' inside printable runs.
usage: python3 -I dlog_lua_calls.py <mcsm cli> <season> <listing.tsv> <out.json>
Run with cwd = repo root (the CLI reads ./s1, ./s2)."""
import sys, re, json, subprocess
from collections import Counter, defaultdict

cli, season, listing, outp = sys.argv[1:5]
names = [ln.split("\t")[0] for ln in open(listing) if ln.strip()]
RUN = re.compile(rb"[\x09\x0a\x0d\x20-\x7e]{6,}")
CALL = re.compile(r"(?<![.:\w])([A-Za-z_][A-Za-z0-9_]*)\s*\(")
LUAISH = re.compile(r"[A-Za-z_]\w*\s*\(.*\)")
KW = set("and or not if then end function local return while for in do else elseif repeat until".split())
calls = Counter()
files = defaultdict(set)
snippet_count = Counter()
refs = defaultdict(list)
for n in names:
    data = subprocess.run([cli, "cat", season, n], capture_output=True, check=True).stdout
    for m in RUN.finditer(data):
        t = m.group(0).decode("ascii")
        if "treehouse" in t.lower():
            refs[n].append(t[:120])
        if not LUAISH.search(t):
            continue
        snippet_count[n] += 1
        for c in CALL.findall(t):
            if c in KW:
                continue
            calls[c] += 1
            files[c].add(n)
json.dump({"season": season, "dlogs": len(names),
           "dlogs_with_snippets": len(snippet_count),
           "calls": {k: {"count": v, "dlogs": len(files[k])} for k, v in calls.most_common()},
           "treehouse_refs": refs}, open(outp, "w"), indent=1)
print(season, "dlogs", len(names), "with lua-ish runs", len(snippet_count), "distinct callee names", len(calls))
