"""Census of Lua text embedded in the treehouse slice's typed JSON: Script-node
mScriptText, every non-empty mScriptVisCond (nodes, choices, cases, folder
children), Rule objects (logic nodes, vis rules, condition rules), and any
chore/prop/scene value that names a .lua resource or holds Lua-looking text.

usage: python3 -I lua_census.py <slice-json-dir> <out-dir>
Writes <out-dir>/dlog_lua_snippets.txt (one snippet per line, newlines escaped,
for api_closure.py --dlog-lua) and prints the counts.
Research aid (SP4 flow trace); outputs are game-derived, keep them off-repo.
"""
import json, os, re, sys
from collections import Counter

jdir, out = sys.argv[1:3]


def walk(o, path, visit):
    if isinstance(o, dict):
        visit(o, path)
        for k, v in o.items():
            walk(v, path + (k,), visit)
    elif isinstance(o, list):
        for i, v in enumerate(o):
            walk(v, path + (i,), visit)


counts = Counter()
snippets = []
calls = Counter()
where = []
LUAISH = re.compile(r"\b[A-Z][A-Za-z_]+\s*\(.*\)")
for sub in sorted(os.listdir(jdir)):
    d = os.path.join(jdir, sub)
    if not os.path.isdir(d):
        continue
    for f in sorted(os.listdir(d)):
        if not f.endswith(".json"):
            continue
        data = json.load(open(os.path.join(d, f)))

        def visit(o, path, f=f, sub=sub):
            t = o.get("$type", "")
            if "mScriptText" in o:
                counts["%s Script node mScriptText" % f] += 1
                txt = o["mScriptText"]
                snippets.append(txt)
                where.append(("script", f, o.get("mbBlocking"), o.get("mbExecuteOnInstanceRetire"), txt))
            v = o.get("mScriptVisCond")
            if isinstance(v, str) and v.strip():
                counts["%s mScriptVisCond (non-empty)" % f] += 1
                snippets.append("return " + v if "return " not in v else v)
                where.append(("viscond", f, path[-3:] if len(path) >= 3 else path, None, v))
            if t == "Rule":
                counts["%s Rule objects" % f] += 1
            if sub not in ("dlog",):
                for k, val in o.items():
                    if isinstance(val, str) and (val.lower().endswith(".lua") or (LUAISH.search(val) and "(" in val and len(val) < 400 and k not in ("mName",))):
                        counts["%s %s string %s" % (sub, k, "lua-file" if val.lower().endswith(".lua") else "lua-ish")] += 1
                        where.append(("other", f, k, None, val[:120]))
        walk(data, (), visit)
for s in snippets:
    for n in re.findall(r"(?<![\w.:])([A-Za-z_][A-Za-z0-9_]*)\s*\(", re.sub(r'"[^"]*"', '""', s)):
        calls[n] += 1
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "dlog_lua_snippets.txt"), "w") as fh:
    for s in snippets:
        fh.write(s.replace("\r", "").replace("\n", "\\n") + "\n")
with open(os.path.join(out, "lua_embedded.tsv"), "w") as fh:
    for w in where:
        fh.write("\t".join(str(x).replace("\n", "\\n") for x in w) + "\n")
for k, v in sorted(counts.items()):
    print("%5d  %s" % (v, k))
print("calls:", ", ".join("%s %d" % kv for kv in calls.most_common()))
