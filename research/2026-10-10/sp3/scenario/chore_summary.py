"""Summarise an `mcsm json` Chore record as a timeline: per agent, each resource
(kind, name, blocks, priority), agent property tracks with their keyframes
(e.g. `Active Camera`, `Runtime: Visible`), voice lines with start times.

usage: python3 -I chore_summary.py <chore.json> [symcache.pkl] [names.txt] [--json out.json]
Research aid; output is game-derived, keep it off-repo.
"""
import sys, os, json, pickle
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dlgflat

KINDS = {dlgflat.crc64(k): k for k in ("Animation", "Chore", "LanguageRes", "SoundEventData", "WalkPath", "PropertySet")}


def symname(s, tab):
    if not isinstance(s, dict):
        return s
    if s.get("name"):
        return s["name"]
    h = s.get("$sym") or s.get("$handle")
    return tab.get(h, "#" + str(h))


def sample_val(v, tab):
    if isinstance(v, dict):
        if "$sym" in v or "$handle" in v:
            return symname(v, tab)
        if "$u64" in v:
            return tab.get(v["$u64"], "#" + v["$u64"])
        if "mCurValue" in v:
            return v["mCurValue"]
        if "$type" in v and "mFileName" in json.dumps(v):
            return json.dumps(v)[:80]
    return v


def summarize(path, tab):
    r = json.load(open(path))["root"]
    ex = r["$extra"]
    res, agents = ex["resources"], ex["agents"]
    out = {"name": r["mName"], "length": r["mLength"], "flags": r["mFlags"], "scene": r.get("mChoreSceneFile"),
           "agents": []}
    owner = {}
    for a in agents:
        for i in a["mResources"]:
            owner.setdefault(i, []).append(a["mAgentName"])
    for a in agents:
        ent = {"agent": a["mAgentName"], "actor": (a.get("mAABinding") or {}).get("mActorName"), "resources": []}
        for i in a["mResources"]:
            cr = res[i]
            h = cr["mhObject"]
            kind = KINDS.get(h.get("typeCrc"), "agent-prop" if cr["mbIsAgentResource"] else ("?" + str(h.get("typeCrc"))))
            nm = symname(cr["mResName"], tab)
            if kind == "LanguageRes" and nm.startswith("#"):
                nm = "lang:" + nm
            item = {"i": i, "kind": kind, "name": nm, "prio": cr["mPriority"], "flags": cr["mFlags"],
                    "enabled": cr["mbEnabled"], "embedded": cr["mbEmbedded"], "len": round(cr["mResLength"], 3),
                    "blocks": [(round(b["mStartTime"], 3), round(b["mEndTime"], 3), b["mbLoopingBlock"], b["mScale"]) for b in cr["mBlocks"]]}
            ca = cr.get("mControlAnimation") or {}
            vals = ((ca.get("$extra") or {}).get("values")) or []
            tracks = {}
            for v in vals:
                vn = symname(v.get("Baseclass_AnimatedValueInterface<T>", {}).get("Baseclass_AnimationValueInterfaceBase", {}).get("mName", {}), tab)
                smp = [(round(s["mTime"], 3), sample_val(s.get("mValue", s.get("$value", "?")), tab)) for s in v.get("mSamples", [])]
                if smp or kind == "agent-prop":
                    tracks[f"{vn} <{v['$type']}>"] = smp
            if kind == "agent-prop" or kind == "LanguageRes" or kind == "SoundEventData":
                item["tracks"] = tracks
            props = [(symname(p["key"], tab), str(sample_val(p["value"], tab))[:120]) for p in (cr.get("mResourceProperties") or {}).get("props", [])]
            if props:
                item["props"] = props
            ent["resources"].append(item)
        out["agents"].append(ent)
    return out


def main():
    args = [a for a in sys.argv[1:]]
    jout = None
    if "--json" in args:
        k = args.index("--json"); jout = args[k + 1]; del args[k:k + 2]
    path = args[0]
    tab = {}
    if len(args) > 1 and args[1] != "-":
        for k, v in pickle.load(open(args[1], "rb")).items():
            tab[f"{k:016x}"] = v[5:] if v.startswith("file:") else v
    if len(args) > 2:
        for ln in open(args[2], encoding="latin-1"):
            ln = ln.strip()
            if ln:
                tab.setdefault(dlgflat.crc64(ln), ln)
    s = summarize(path, tab)
    if jout:
        json.dump(s, open(jout, "w"), indent=1)
    print(f"CHORE {s['name']} len={s['length']:.3f} flags={s['flags']} scene={s['scene']}")
    for a in s["agents"]:
        print(f"  AGENT {a['agent']} (actor {a['actor']}) {len(a['resources'])} res")
        for it in sorted(a["resources"], key=lambda x: (x["blocks"][0][0] if x["blocks"] else -1)):
            b = " ".join(f"[{x[0]}-{x[1]}{' loop' if x[2] else ''}{'' if x[3] == 1 else ' x' + str(x[3])}]" for x in it["blocks"])
            print(f"    {it['kind']:<14} {it['name'][:70]:<70} p={it['prio']} f={it['flags']}{'' if it['enabled'] else ' DISABLED'}{' EMB' if it['embedded'] else ''} {b}")
            for tn, smp in (it.get("tracks") or {}).items():
                if it["kind"] == "agent-prop" or any(w in tn for w in ("Camera", "Visible", "Lens")):
                    print(f"        track {tn}: {str(smp)[:300]}")


if __name__ == "__main__":
    main()
