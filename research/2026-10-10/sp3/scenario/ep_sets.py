"""Which copy of each slice file would an Ep101 boot load? Reads the plain-text
_resdesc_*.lua set descriptors (name, priority, enableMode, logicalDestination)
and the SP1 catalog, then compares the global winner with the best copy among
sets plausibly mounted for Ep101 (constant sets + sets whose logicalDestination
is <Minecraft101>, + the bootable Minecraft101 set itself).  [INF model]
usage: python3 -I ep_sets.py <resdesc_dir> <catalog files.jsonl> <manifest.json> [episode=101]
"""
import sys, os, re, json
from collections import defaultdict, Counter
rd, cat, man = sys.argv[1:4]
ep = sys.argv[4] if len(sys.argv) > 4 else "101"
sets = {}
for f in os.listdir(rd):
    if not f.startswith("_resdesc_") or not f.endswith(".lua"):
        continue
    t = open(os.path.join(rd, f), encoding="latin-1").read()
    g = lambda k: (re.search(r'set\.%s\s*=\s*"?([^"\n]*)"?' % k, t) or [None, None])[1]
    if g("name"):
        sets[g("name")] = {"prio": int(g("priority") or 0), "mode": g("enableMode"), "dest": g("logicalDestination")}
def active(s):
    d = sets.get(s)
    if not d:
        return None
    if d["mode"] == "constant":
        return True
    if d["mode"] == "bootable":
        return s == f"Minecraft{ep}"
    if d["mode"] == "localization":
        return d["dest"] in (f"<Minecraft{ep}>",) or not re.search(r"<Minecraft1\d\d>", d["dest"] or "")
    return False
names = set(n for v in json.load(open(man))["files"].values() for n in v)
copies = defaultdict(list)
for l in open(cat):
    d = json.loads(l)
    if d["name"] in names:
        copies[d["name"]].append(d)
stat = Counter(); diff = []
for n, cs in copies.items():
    w = [x for x in cs if x["winner"]][0]
    act = [x for x in cs if active(x["set"])]
    unknown = [x for x in cs if active(x["set"]) is None]
    if unknown:
        stat["has copy in set without descriptor"] += 1
    if not act:
        stat["no Ep%s-active copy" % ep] += 1; diff.append((n, w["set"], None)); continue
    best = min(act, key=lambda x: x["rank"])
    if best["archive"] == w["archive"]:
        stat["winner is Ep-active"] += 1
    elif best["size"] == w["size"]:
        stat["different archive, same size"] += 1
    else:
        stat["different archive, different size"] += 1; diff.append((n, w["set"], best["set"]))
print(json.dumps(stat, indent=1))
print(Counter((d[1], d[2]) for d in diff).most_common(20))
