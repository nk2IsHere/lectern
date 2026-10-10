"""Census of node/child/condition/prop usage in a flattened dlog (names only)."""
import sys, os, json, re
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dlgflat
g = dlgflat.load(sys.argv[1], [l.strip() for l in open(sys.argv[2], encoding="latin-1") if l.strip()])
C = Counter()
def walkprops(o, where):
    p = ((o.get("mDlgObjectProps") or {}).get("$extra") or {})
    for kind, ps in p.items():
        for e in ps.get("props", []):
            C[f"userprop {where}.{kind}: {e['key']} <{e['type']}>"] += 1
def vis(o, where):
    v = o.get("mVisCond") or {}
    if (v.get("$extra") or {}).get("rule"): C[f"vis-rule on {where}"] += 1
    if v.get("mScriptVisCond"): C[f"vis-lua on {where}"] += 1
    if v.get("mbDiesOff"): C[f"diesOff on {where}"] += 1
for n in g["nodes"]:
    t = n["$type"][7:]
    C[f"node {t}"] += 1
    walkprops(n, t); vis(n, t)
    C[f"chainCC {n.get('mChainContextTypeID')}"] += 1
    if t == "Exchange":
        for e in n.get("mEntries") or []: C[f"exchange entry type {e['mType']}"] += 1
        C[f"exchange flags {n.get('mFlags')}"] += 1
        C["exchange has chore" if n.get("mhChore") not in (None, "#0000000000000000") else "exchange NO chore"] += 1
    if t == "Jump": C[f"jump class{n['mJumpTargetClass']} beh{n['mJumpBehavior']} vis{n['mVisibilityBehavior']} {'byName' if not str(n['mJumpToName']).startswith('#0000') else ('byLink' if n['mJumpToLink']['to'] not in ('END','_*_**_TheEnd_**_*_') else 'noTarget')}"] += 1
    if t == "Idle": C[f"idle slot{n['mIdleSlot']} {'chore' if n['mhIdle']!='#0000000000000000' else 'null(kill)'}"] += 1
    if t == "Wait":
        for c in n.get("DlgConditionSet") or []: C[f"wait cond {c['$type']} class{c.get('mDurationClass')}"] += 1
    if t == "Script":
        C[f"script blocking={n['mbBlocking']} onRetire={n['mbExecuteOnInstanceRetire']}"] += 1
        for f in set(re.findall(r"([A-Za-z_]\w*)\s*\(", n["mScriptText"])): C[f"script calls {f}"] += 1
    if t == "Logic":
        r = n["mRule"]
        for grp in ("mConditions", "mActions", "mElse"):
            for agent, it in (r[grp].get("mItems") or {}).items():
                C[f"logic {grp} agent {agent}"] += 1
    for key in ("mPreChoice", "mChoices", "mPostChoice", "mCases"):
        cs = n.get(key)
        if isinstance(cs, dict):
            for c in cs.get("DlgChildSet", []):
                C[f"child {key} {c['$type']}"] += 1
                walkprops(c, key); vis(c, key)
                for cc in c.get("DlgConditionSet") or []: C[f"child cond {cc['$type']}"] += 1
for f in g["folders"]:
    for c in f.get("DlgChildSet", []): C[f"child folder {c['$type']}"] += 1
for k, v in sorted(C.items()): print(f"{v:5}  {k}")
