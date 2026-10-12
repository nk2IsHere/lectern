"""Build a candidate-name list for resolving Symbol CRCs in the treehouse dlog:
every string constant in the Ep101 Lua dump, every quoted string in the dlog's
script text, names derived from chore files (env_<dlg>_<start>_<n>.chore ->
<start>), prop keys/values in the slice JSON, plus the older names.txt.

usage: python3 -I names_extra.py <lua101-dir> <slice-json-dir> <old-names.txt> <out.txt>
Research aid (SP4 flow trace); the output is game-derived, keep it off-repo.
"""
import json, os, re, sys

lua_dir, json_dir, old, out = sys.argv[1:5]
names = set()
for ln in open(old, encoding="latin-1"):
    ln = ln.strip()
    if ln:
        names.add(ln)
# printable runs in the decrypted Lua chunks (string constants, debug names)
for f in os.listdir(lua_dir):
    if not f.endswith(".lua"):
        continue
    b = open(os.path.join(lua_dir, f), "rb").read()
    for m in re.finditer(rb"[\x20-\x7e]{2,160}", b):
        names.add(m.group().decode("latin-1"))
    names.add(f[:-4])
# every string in the slice JSON (keys and values), and chore-derived names
def walk(o):
    if isinstance(o, dict):
        for k, v in o.items():
            names.add(k)
            walk(v)
    elif isinstance(o, list):
        for v in o:
            walk(v)
    elif isinstance(o, str):
        names.add(o)
        for m in re.finditer(r'"([^"\n]{1,160})"', o):
            names.add(m.group(1))
for root, _, files in os.walk(json_dir):
    for f in files:
        if f.endswith(".json") and ("dlog" in root or "prop" in root or "scene" in root):
            walk(json.load(open(os.path.join(root, f))))
        names.add(f.replace(".json", ""))
extra = set()
for n in names:
    m = re.match(r"(?:env|bg)_[A-Za-z0-9]+_(.+?)(?:_\d+)?\.chore$", n)
    if m:
        extra.add(m.group(1))
        extra.add(re.sub(r"_blocker\d*$", "", m.group(1)))
    m = re.match(r"(?:env|bg)_forestTreehouse_(.+?)_\d+$", n)
    if m:
        extra.add(m.group(1))
names |= extra
# common Telltale dialog node naming
for pre in ("cs_", "use_", "logic_", "timer_", "struggle_", "action_", "look_", "talk_", "qte_"):
    for n in list(extra):
        extra.add(pre + n)
names |= extra
with open(out, "w", encoding="latin-1", errors="replace") as fh:
    for n in sorted(names):
        if "\n" not in n:
            fh.write(n + "\n")
print(len(names), "names")
