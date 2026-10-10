"""Walk a flattened Telltale dialog (see dlgflat.py) from a named start node and
print each chain as an indented outline: node kind, chore, landb line ids with
speaker/text, script text, logic rules, choices, jumps.

usage: python3 -I dlgwalk.py <dlog.json> <landb.json> <names.txt> <symcache.pkl|-> <entry>|--all|--census [--maxdepth N] [--textlen N]
Research aid; prints game-derived content, redirect output off-repo.
"""
import sys, os, json, pickle, re
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dlgflat

args = sys.argv[1:]
opts = {}
while args and args[-1].isdigit() and len(args) >= 2 and args[-2].startswith("--"):
    opts[args[-2]] = int(args[-1]); args = args[:-2]
dlog_p, landb_p, names_p, cache_p, entry = args[:5]
MAXD = opts.get("--maxdepth", 40)
TEXTLEN = opts.get("--textlen", 70)

symtab = {}
if cache_p != "-":
    for k, v in pickle.load(open(cache_p, "rb")).items():
        symtab[f"{k:016x}"] = v[5:] if v.startswith("file:") else v
names = [ln.strip() for ln in open(names_p, encoding="latin-1") if ln.strip()]
g = dlgflat.load(dlog_p, names, symtab)

lan = json.load(open(landb_p))["root"]["mLanguageResources"]["$map"]
LINES = {}
for k, r in lan:
    loc = r["mResolvedLocalData"]
    LINES[k] = {"speaker": loc["mPrefix"], "text": loc["mText"], "flags": r["mFlags"],
                "anm": r["mhAnimation"].get("file"), "wav": r["mhVoiceData"].get("file")}

TAG = re.compile(r"\[[^\]]*\]|\{[^}]*\}")


def line(langid):
    l = LINES.get(langid)
    if not l:
        return f"{langid} <not in landb>"
    t = TAG.sub("", l["text"]).strip()
    if len(t) > TEXTLEN:
        t = t[:TEXTLEN] + "..."
    tags = TAG.findall(l["text"])
    extra = f" alt-voice={l['wav']}" if l["wav"] else ""
    return f"{langid} {l['speaker'] or '-'} (flags {l['flags']:#x}{extra}) \"{t}\"" + (f" tags={len(tags)}" if tags else "")


nodes = {n["DlgObjIDOwner"]: n for n in g["nodes"]}
children = {}
for f in g["folders"]:
    for c in f.get("DlgChildSet", []):
        children[c["DlgObjIDOwner"]] = (c, "folder")
for n in g["nodes"]:
    for key in ("mChoices", "mPreChoice", "mPostChoice", "mCases"):
        cs = n.get(key)
        if isinstance(cs, dict):
            for c in cs.get("DlgChildSet", []):
                children[c["DlgObjIDOwner"]] = (c, key)
starts = {n["mName"]: n for n in g["nodes"] if n["$type"] == "DlgNodeStart"}


def rule_str(r):
    if not r:
        return ""
    def grp(gp, label):
        items = []
        for agent, it in (gp.get("mItems") or {}).items():
            for p in it.get("props", []):
                neg = "not " if (it.get("mKeyNegateList") or {}).get(p["key"]) else ""
                cmp = (it.get("mKeyComparisonList") or {}).get(p["key"], 0)
                items.append(f"{neg}{agent}[{p['key']!s}]{'==' if label != 'do' else '='}{json.dumps(p['value'])}" + (f"(cmp{cmp})" if cmp else ""))
        for sub in gp.get("mLogicGroups") or []:
            s = grp(sub, label)
            if s:
                items.append(f"({s})")
        op = {1: " and ", 2: " or "}.get(gp.get("mOperator"), f" op{gp.get('mOperator')} ")
        return op.join(items)
    parts = []
    for key, label in (("mConditions", "if"), ("mActions", "do"), ("mElse", "else")):
        s = grp(r.get(key) or {}, label)
        if s:
            parts.append(f"{label} {s}")
    return "; ".join(parts) or "(empty rule)"


def vis(o):
    v = o.get("mVisCond") or {}
    out = []
    ex = v.get("$extra") or {}
    if ex.get("rule"):
        out.append("vis-rule: " + rule_str(ex["rule"]))
    if v.get("mScriptVisCond"):
        out.append("vis-lua: " + v["mScriptVisCond"])
    if v.get("mbDiesOff"):
        out.append("diesOff")
    return out


def uprops(o):
    p = ((o.get("mDlgObjectProps") or {}).get("$extra") or {})
    res = []
    for kind, ps in p.items():
        for e in ps.get("props", []):
            val = e["value"]
            if isinstance(val, dict) and "langid" in val:
                val = "line " + line(val["langid"])
            elif isinstance(val, dict) and "mCurValue" in val:
                val = val["mCurValue"]
            res.append(f"{kind}.{e['key']}={val}")
    return res


def cond_str(cs):
    out = []
    for c in cs or []:
        t = c["$type"]
        if t == "DlgConditionInput":
            out.append("input")
        elif t == "DlgConditionTime":
            out.append(f"time {c.get('mSeconds')}s (class {c.get('mDurationClass')})")
        elif t == "DlgConditionRule":
            out.append("rule " + rule_str(c.get("mRule")))
        else:
            out.append(t)
    return out


census = Counter()


def walk_chain(first, depth, seen, out):
    nid = first
    while nid and nid not in ("END", "_*_**_TheEnd_**_*_") and depth <= MAXD:
        n = nodes.get(nid)
        if n is None:
            out.append("  " * depth + f"?? {nid}")
            return
        if nid in seen:
            out.append("  " * depth + f"(-> already shown {n['$type'][7:]} {n['mName'] if not str(n['mName']).startswith('#') else nid})")
            return
        seen.add(nid)
        out.extend(describe(n, depth, seen))
        nid = (n.get("mNext") or {}).get("to")


def describe(n, depth, seen):
    t = n["$type"][7:]
    census[t] += 1
    pad = "  " * depth
    nm = n.get("mName")
    nm = "" if not nm or nm == "#0000000000000000" else f" '{nm}'"
    head = f"{pad}{t}{nm}"
    out = []
    extra = vis(n) + uprops(n)
    if t == "Exchange":
        out.append(f"{head}: chore={n.get('mhChore')} prio={n.get('mPriority')} flags={n.get('mFlags')}")
        lines = ((n.get("$extra") or {}).get("lines") or {}).get("mLines") or {}
        ents = n.get("mEntries") or []
        for e in ents:
            l = lines.get(str(e["mID"]))
            if e["mType"] == 1 and l:
                out.append(f"{pad}  line {line(l['mLangResProxy']['langid'])}")
            else:
                out.append(f"{pad}  entry id={e['mID']} type={e['mType']}")
    elif t == "Script":
        out.append(f"{head}: lua `{n.get('mScriptText')}` blocking={n.get('mbBlocking')} onRetire={n.get('mbExecuteOnInstanceRetire')}")
    elif t == "Logic":
        out.append(f"{head}: {rule_str(n.get('mRule'))}")
    elif t == "Jump":
        out.append(f"{head}: to={n.get('mJumpToLink', {}).get('to')} name={n.get('mJumpToName')} class={n.get('mJumpTargetClass')} behavior={n.get('mJumpBehavior')} transp={n.get('mChoiceTransparency')} visb={n.get('mVisibilityBehavior')} dlg={n.get('mhJumpToDlg')}")
        tgt = n.get("mJumpToLink", {}).get("to")
        if tgt in nodes and nodes[tgt]["$type"] == "DlgNodeStart":
            out.append(f"{pad}  (jump target is Start '{nodes[tgt]['mName']}')")
    elif t == "Wait":
        out.append(f"{head}: {cond_str(n.get('DlgConditionSet'))}")
    elif t == "Idle":
        out.append(f"{head}: idle={n.get('mhIdle')} slot={n.get('mIdleSlot')} transTime={n.get('mTransitionTimeOverride')} style={n.get('mTransitionStyleOverride')}")
    elif t == "Text":
        out.append(f"{head}: {line(n['mLangResProxy']['langid'])}")
    elif t == "Notes":
        out.append(f"{head}: note \"{(n.get('mNoteText') or '')[:100]}\"")
    elif t == "Chore":
        out.append(f"{head}: chore={n.get('mChore')} {n}")
    elif t in ("Choices", "Conditional", "Sequence", "Parallel"):
        out.append(f"{head}")
    else:
        out.append(f"{head}")
    for e in extra:
        out.append(f"{pad}  [{e}]")
    for key, label in (("mPreChoice", "pre-choice"), ("mChoices", "choice"), ("mPostChoice", "post-choice"), ("mCases", "case")):
        cs = n.get(key)
        if not isinstance(cs, dict):
            continue
        for i, c in enumerate(cs.get("DlgChildSet", [])):
            cm = c.get("mName")
            cm = "" if not cm or cm == "#0000000000000000" else f" '{cm}'"
            bits = cond_str(c.get("DlgConditionSet")) + vis(c) + uprops(c)
            out.append(f"{pad}  -- {label} {i}{cm}: " + " | ".join(bits))
            walk_chain((c.get("mLink") or {}).get("to"), depth + 2, seen, out)
    for key in ("mElements",):
        if n.get(key):
            out.append(f"{pad}  elements: {json.dumps(n[key])[:300]}")
    return out


if entry == "--census":
    print(Counter(n["$type"] for n in g["nodes"]))
    print("starts:", sorted(starts))
    sys.exit()
entries = sorted(starts) if entry == "--all" else [entry]
for e in entries:
    st = starts.get(e)
    if not st:
        print("no start", e, "; have", sorted(starts)); continue
    print(f"\n######## START {e}  ({st['DlgObjIDOwner']})")
    for x in vis(st) + uprops(st):
        print(f"  [{x}]")
    out = []
    walk_chain(st["mNext"]["to"], 1, set(), out)
    print("\n".join(out))
