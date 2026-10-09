"""Scan decrypted MCSM Lua (5.2 bytecode or plain source) for global reads/writes/calls.

usage: python3 -I scan_globals.py <research-narrative dir>
Writes <dir>/lua-analysis/scan_<season>.json (per-file facts) for s1 and s2.
"""
import sys, os, glob, json, re
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luac52 as L

O = L.OP
JUMPS = {O["JMP"], O["FORLOOP"], O["FORPREP"], O["TFORLOOP"]}
CONDS = {O["EQ"], O["LT"], O["LE"], O["TEST"], O["TESTSET"]}
NO_A_WRITE = {O["SETTABUP"], O["SETUPVAL"], O["SETTABLE"], O["SETLIST"],
              O["JMP"], O["EQ"], O["LT"], O["LE"], O["TEST"], O["RETURN"],
              O["TFORLOOP"], O["EXTRAARG"]}


def analyse_function(f, fid, out):
    env = L.env_upvals(f)
    code = f.code
    targets = set()
    for pc, ins in enumerate(code):
        op, a, b, c, bx, sbx = L.dec(ins)
        if op in JUMPS:
            targets.add(pc + 1 + sbx)
        elif op in CONDS:
            targets.add(pc + 2)
        elif op == O["LOADBOOL"] and c:
            targets.add(pc + 2)
    reg = {}
    tcount = [0]

    def clear_from(x):
        for k in [k for k in reg if k >= x]:
            del reg[k]

    def rk_val(x):
        if x & 0x100:
            return None
        return reg.get(x)

    for pc, ins in enumerate(code):
        if pc in targets:
            reg.clear()
        op, a, b, c, bx, sbx = L.dec(ins)
        line = f.lineinfo[pc] if pc < len(f.lineinfo) else None
        if op == O["GETTABUP"]:
            name = L.kstr(f, c)
            if b in env and name is not None:
                out["reads"][name] += 1
                out["read_sites"].append((fid, name, line))
                reg[a] = ("G", name)
            else:
                reg.pop(a, None)
        elif op == O["GETTABLE"]:
            src = reg.get(b)
            key = L.kstr(f, c)
            if src and src[0] == "G" and key is not None:
                q = src[1] + "." + key
                out["field_reads"][q] += 1
                out["field_read_sites"].append((fid, q))
                reg[a] = ("Q", q)
            else:
                reg.pop(a, None)
        elif op == O["SELF"]:
            src = reg.get(b)
            key = L.kstr(f, c)
            if key is not None:
                out["self_methods"][key] += 1
                out["self_sites"].append((fid, key))
            if src and src[0] == "G" and key is not None:
                q = src[1] + "." + key
                out["field_reads"][q] += 1
                out["field_read_sites"].append((fid, q))
                reg[a] = ("Q", q)
            else:
                reg.pop(a, None)
            if src is not None:
                reg[a + 1] = src
            else:
                reg.pop(a + 1, None)
        elif op == O["SETTABUP"]:
            name = L.kstr(f, b)
            if a in env and name is not None:
                v = rk_val(c)
                kind = "value"
                if v and v[0] == "C":
                    kind = "function"
                    out["func_defs"][name].append(f"{fid}/{v[1]}")
                elif v and v[0] == "T":
                    kind = "table"
                    out["table_alias"][v[1]] = name
                elif c & 0x100:
                    kind = "const"
                out["writes"][name] += 1
                out["write_kinds"][name].add(kind)
                out["write_sites"].append((fid, name, line, kind))
        elif op == O["SETTABLE"]:
            dst = reg.get(a)
            key = L.kstr(f, b)
            v = rk_val(c)
            if dst and key is not None:
                if dst[0] == "G":
                    q = dst[1] + "." + key
                    if dst[1] == "_G":
                        out["writes"][key] += 1
                        out["write_kinds"][key].add("via_G")
                        if v and v[0] == "C":
                            out["func_defs"][key].append(f"{fid}/{v[1]}")
                    out["field_writes"][q] += 1
                    if v and v[0] == "C":
                        out["func_defs"][q].append(f"{fid}/{v[1]}")
                elif dst[0] == "T":
                    if v and v[0] == "C":
                        out["anon_table_funcs"][dst[1]].append((key, f"{fid}/{v[1]}"))
                    else:
                        out["anon_table_fields"][dst[1]].append(key)
        elif op == O["CLOSURE"]:
            reg[a] = ("C", bx)
        elif op == O["NEWTABLE"]:
            tcount[0] += 1
            reg[a] = ("T", f"{fid}#t{pc}")
        elif op == O["MOVE"]:
            if b in reg:
                reg[a] = reg[b]
            else:
                reg.pop(a, None)
        elif op in (O["CALL"], O["TAILCALL"]):
            fn = reg.get(a)
            if fn and fn[0] == "G":
                out["calls"][fn[1]] += 1
            elif fn and fn[0] == "Q":
                out["field_calls"][fn[1]] += 1
            clear_from(a)
        elif op == O["LOADNIL"]:
            for r in range(a, a + b + 1):
                reg.pop(r, None)
        elif op == O["VARARG"]:
            clear_from(a)
        elif op == O["TFORCALL"]:
            clear_from(a + 3)
        elif op in (O["FORLOOP"], O["FORPREP"]):
            for r in (a, a + 3):
                reg.pop(r, None)
        elif op in NO_A_WRITE:
            pass
        else:
            reg.pop(a, None)
    for k in f.consts:
        if isinstance(k, tuple) and k[1] is not None:
            out["strings"].add(k[1])


def resolve_local_fn_refs(funcs, out):
    """GETUPVAL of an upvalue that captures a parent's local which holds a closure
    (local function helpers) -> (fid, target proto fid)."""
    def owner_reg(fid, upidx):
        f = funcs[fid]
        while True:
            if upidx >= len(f.upvals):
                return None
            instack, idx = f.upvals[upidx]
            parent_fid = fid.rsplit("/", 1)[0] if "/" in fid else None
            if parent_fid is None:
                return None
            if instack:
                return parent_fid, idx
            fid, upidx, f = parent_fid, idx, funcs[parent_fid]

    closures_by_reg = {}
    for fid, f in funcs.items():
        m = defaultdict(set)
        for ins in f.code:
            op, a, b, c, bx, sbx = L.dec(ins)
            if op == O["CLOSURE"]:
                m[a].add(f"{fid}/{bx}")
        closures_by_reg[fid] = m
    for fid, f in funcs.items():
        for ins in f.code:
            op, a, b, c, bx, sbx = L.dec(ins)
            if op == O["GETUPVAL"]:
                r = owner_reg(fid, b)
                if r:
                    for tgt in closures_by_reg[r[0]].get(r[1], ()):
                        out["local_fn_refs"].append((fid, tgt))


def analyse_bytecode(data):
    main = L.load_chunk(data)
    out = new_out()
    out["form"] = "bytecode"
    out["source_name"] = main.source
    funcs = {}

    def rec(f, fid):
        funcs[fid] = f
        analyse_function(f, fid, out)
        for i, p in enumerate(f.protos):
            rec(p, f"{fid}/{i}")

    rec(main, "main")
    out["nfuncs"] = len(funcs)
    resolve_local_fn_refs(funcs, out)
    out["func_lines"] = {fid: [f.linedefined, f.lastlinedefined] for fid, f in funcs.items()}
    # bind anonymous tables assigned to globals: fields become Global.field defs
    for tid, gname in out["table_alias"].items():
        for key, pid in out["anon_table_funcs"].get(tid, []):
            out["func_defs"][gname + "." + key].append(pid)
            out["field_writes"][gname + "." + key] += 1
        for key in out["anon_table_fields"].get(tid, []):
            out["field_writes"][gname + "." + key] += 1
    return out


KEYWORDS = set("and break do else elseif end false for function goto if in local nil not or repeat return then true until while".split())
TOK = re.compile(r'''--\[(=*)\[.*?\]\1\]|--[^\n]*|\[(=*)\[.*?\]\2\]|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|[A-Za-z_][A-Za-z0-9_]*|\S''', re.S)


def analyse_source(text):
    """Regex/token-level scan of plain Lua source (loose resdesc descriptors and
    exe-embedded Lua). Approximation: locals/params are file-scoped."""
    out = new_out()
    out["form"] = "source"
    toks = [m.group(0) for m in TOK.finditer(text)]
    toks = [t for t in toks if not t.startswith("--")]
    locals_ = set()
    i = 0
    depth_brace = 0
    while i < len(toks):
        t = toks[i]
        prev = toks[i - 1] if i else ""
        nxt = toks[i + 1] if i + 1 < len(toks) else ""
        if t == "{":
            depth_brace += 1
        elif t == "}":
            depth_brace -= 1
        if t[0] in "\"'" or t.startswith("[["):
            out["strings"].add(t[1:-1] if t[0] in "\"'" else t)
        elif t == "local":
            j = i + 1
            if toks[j] == "function":
                locals_.add(toks[j + 1])
                k = j + 2
                if toks[k] == "(":
                    k += 1
                    while toks[k] != ")":
                        if re.match(r"[A-Za-z_]", toks[k]):
                            locals_.add(toks[k])
                        k += 1
                i = k + 1
                continue
            while j < len(toks) and re.match(r"[A-Za-z_]", toks[j]):
                locals_.add(toks[j])
                if toks[j + 1] == ",":
                    j += 2
                else:
                    break
            i = j + 1
            continue
        elif t == "function":
            j = i + 1
            if re.match(r"[A-Za-z_]", toks[j]):
                name = toks[j]; k = j + 1
                q = name
                while toks[k] in (".", ":"):
                    q += toks[k] + toks[k + 1]; k += 2
                if q == name and name not in locals_:
                    out["writes"][name] += 1
                    out["write_kinds"][name].add("function")
                    out["func_defs"][name].append("src")
                elif q != name:
                    out["func_defs"][q.replace(":", ".")].append("src")
                    out["field_writes"][q.replace(":", ".")] += 1
                    if name not in locals_:
                        out["reads"][name] += 1
                j = k
            # parameters
            if toks[j] == "(":
                k = j + 1
                while toks[k] != ")":
                    if re.match(r"[A-Za-z_]", toks[k]):
                        locals_.add(toks[k])
                    k += 1
                j = k + 1
            i = j
            continue
        elif t == "for":
            j = i + 1
            while re.match(r"[A-Za-z_]", toks[j]) and toks[j] not in KEYWORDS:
                locals_.add(toks[j])
                if toks[j + 1] == ",":
                    j += 2
                else:
                    break
            i = j + 1
            continue
        elif re.match(r"[A-Za-z_]", t) and t not in KEYWORDS:
            if prev in (".", ":") or t in locals_:
                pass
            elif depth_brace > 0 and nxt == "=" and toks[i + 2] != "=":
                pass  # table constructor key
            elif nxt == "=" and (i + 2 < len(toks) and toks[i + 2] != "="):
                out["writes"][t] += 1
                out["write_kinds"][t].add("value")
            else:
                out["reads"][t] += 1
                if nxt == "(" or (nxt and nxt[0] in "\"'") or nxt == "{":
                    out["calls"][t] += 1
                # qualified access G.f(...)
                if nxt == "." and i + 2 < len(toks):
                    q = t + "." + toks[i + 2]
                    out["field_reads"][q] += 1
                    if i + 3 < len(toks) and toks[i + 3] == "(":
                        out["field_calls"][q] += 1
        i += 1
    out["nfuncs"] = 0
    return out


def new_out():
    return {
        "reads": Counter(), "calls": Counter(), "writes": Counter(),
        "write_kinds": defaultdict(set), "func_defs": defaultdict(list),
        "field_reads": Counter(), "field_calls": Counter(), "field_writes": Counter(),
        "self_methods": Counter(), "strings": set(), "read_sites": [], "field_read_sites": [], "self_sites": [], "local_fn_refs": [],
        "write_sites": [], "table_alias": {}, "anon_table_funcs": defaultdict(list),
        "anon_table_fields": defaultdict(list),
    }


def jsonable(o):
    if isinstance(o, set):
        return sorted(o)
    if isinstance(o, dict):
        return {k: jsonable(v) for k, v in o.items()}
    if isinstance(o, (list, tuple)):
        return [jsonable(v) for v in o]
    return o


def main():
    root = sys.argv[1]
    for season in ("s1", "s2"):
        listing = {}
        lp = os.path.join(root, "lua-analysis", f"{season}_lua_listing.tsv")
        for ln in open(lp, encoding="utf-8"):
            parts = ln.rstrip("\n").split("\t")
            if len(parts) >= 4:
                listing[parts[0]] = {"size": int(parts[1]), "archive": parts[2], "set": parts[3]}
        allc = len(sys.argv) > 2 and sys.argv[2] == "all"
        setof = {}
        if allc:
            for ln in open(os.path.join(root, "lua-analysis", f"{season}_lua_listing_allcopies.tsv"), encoding="utf-8"):
                parts = ln.rstrip("\n").split("\t")
                if len(parts) >= 4:
                    setof[parts[2]] = parts[3]
        result = {}
        arch_pattern = f"lua-{season}/_allcopies/*/*.lua" if allc else f"lua-{season}/*.lua"
        for kind, pattern in (("archive", arch_pattern), ("loose", f"lua-{season}/_loose/*.lua"),
                              ("exe", f"lua-{season}/_exe_embedded/*.lua")):
            for p in sorted(glob.glob(os.path.join(root, pattern))):
                name = os.path.basename(p)
                if allc and kind == "archive":
                    arch = os.path.basename(os.path.dirname(p))
                    name = f"{arch}/{name}"
                data = open(p, "rb").read()
                if data[:4] == b"\x1bLua":
                    out = analyse_bytecode(data)
                else:
                    out = analyse_source(data.decode("latin-1"))
                out["kind"] = kind
                if allc and kind == "archive":
                    out.update({"archive": arch, "set": setof.get(arch, ""), "size": len(data)})
                else:
                    out.update(listing.get(name, {}) if kind == "archive" else
                               {"archive": "(loose Archives/)" if kind == "loose" else "(embedded in exe)", "set": ""})
                for k in ("table_alias", "anon_table_funcs", "anon_table_fields"):
                    out.pop(k, None)
                result[f"{kind}:{name}"] = jsonable(out)
        dst = os.path.join(root, "lua-analysis", f"scan_{season}{'_all' if allc else ''}.json")
        with open(dst, "w") as fh:
            json.dump(result, fh, indent=1, sort_keys=True)
        print(season, len(result), "files ->", dst)


if __name__ == "__main__":
    main()
