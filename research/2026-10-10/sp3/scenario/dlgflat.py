"""Flatten an `mcsm json` Dlg (dlog) record into compact per-node dicts.

usage (library): import dlgflat; g = dlgflat.load(path_to_dlog_json, extra_names)
usage (cli):     python3 -I dlgflat.py <dlog.json> <out.json> [names.txt ...]
  names.txt files are newline lists of candidate strings used to resolve
  Symbol CRCs (crc64/ECMA-182 of the lowercased string).
Research aid; outputs are game-derived and belong off-repo.
"""
import json, sys

END = "988d0903f713877b"


def _crc64_table():
    poly = 0x42F0E1EBA9EA3693
    t = []
    for i in range(256):
        c = i << 56
        for _ in range(8):
            c = ((c << 1) ^ poly) if c & (1 << 63) else (c << 1)
            c &= 0xFFFFFFFFFFFFFFFF
        t.append(c)
    return t


_T = _crc64_table()


def crc64(s):
    c = 0
    for b in s.lower().encode("latin-1"):
        c = _T[((c >> 56) ^ b) & 0xFF] ^ ((c << 8) & 0xFFFFFFFFFFFFFFFF)
    return f"{c:016x}"


def compact(o):
    """Collapse MetaStream JSON wrappers into plain values."""
    if isinstance(o, list):
        return [compact(v) for v in o]
    if not isinstance(o, dict):
        return o
    if "$sym" in o:
        return o.get("name") or ("#" + o["$sym"])
    if "$handle" in o:
        return o.get("file") or ("#" + o["$handle"])
    if "$map" in o:
        m = o["$map"]
        if isinstance(m, list):
            return {str(compact(k)) if not isinstance(compact(k), (dict, list)) else json.dumps(compact(k)): compact(v) for k, v in m}
        return m
    t = o.get("$type")
    if t == "DlgObjIDOwner":
        return compact(o["mDlgObjID"]["mID"])
    if t == "DlgObjID":
        return compact(o["mID"])
    if t == "DlgNodeLink":
        return {"to": compact(o["Baseclass_DlgObjIDOwner"]), "cc": o.get("mRequiredCCType")}
    if t == "LanguageResProxy":
        return {"langid": o.get("mID")}
    out = {}
    for k, v in o.items():
        if k.startswith("Baseclass_"):
            cv = compact(v)
            if isinstance(cv, dict):
                for k2, v2 in cv.items():
                    out.setdefault(k2, v2)
            else:
                out[k[len("Baseclass_"):]] = cv
        else:
            out[k] = compact(v)
    return out


def load(path, names=(), symtab=None):
    d = json.load(open(path))
    root = d["root"]
    ex = root["$extra"]
    symtab = dict(symtab or {})
    symtab.update({crc64(n): n for n in names})
    symtab[END] = "END"

    def fix(o):
        if isinstance(o, str) and o.startswith("#"):
            return symtab.get(o[1:], o)
        if isinstance(o, list):
            return [fix(v) for v in o]
        if isinstance(o, dict):
            return {k: fix(v) for k, v in o.items()}
        return o

    nodes = [fix(compact(n)) for n in ex["nodes"]]
    folders = [fix(compact(f)) for f in ex["folders"]]
    return {"name": root["mName"], "folders": folders, "nodes": nodes}


if __name__ == "__main__":
    names = []
    for p in sys.argv[3:]:
        names += [ln.strip() for ln in open(p, encoding="latin-1") if ln.strip()]
    g = load(sys.argv[1], names)
    json.dump(g, open(sys.argv[2], "w"), indent=1)
    print(len(g["nodes"]), "nodes", len(g["folders"]), "folders")
