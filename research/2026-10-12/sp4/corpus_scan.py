"""SP4 Lua corpus census: language features and opcodes used by MCSM's Lua 5.2
(4-byte float) bytecode. Parses only; never executes game code.

usage: python3 -I corpus_scan.py <season-tag> [--flat] <dir-or-file>... --out <json>
  --flat: only the directory's own *.lua files (the winners), not subdirectories.
  Directories are searched recursively for *.lua (decrypted bytecode chunks).
Output: one JSON with season totals plus per-file rows (game-derived: keep off-repo).
"""
import sys, os, json, struct
from collections import Counter, defaultdict

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "lua"))
import luac52 as L

LIBS = {"string", "table", "math", "coroutine", "os", "io", "debug", "package", "bit32", "utf8", "_G"}
BASE_FUNCS = {
    "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "pcall", "xpcall",
    "error", "assert", "require", "dofile", "loadfile", "loadstring", "load", "getfenv", "setfenv",
    "unpack", "module", "select", "type", "tostring", "tonumber", "next", "pairs", "ipairs",
    "collectgarbage", "print", "_G", "_VERSION", "arg", "newproxy", "gcinfo",
}
STRING_METHODS = {"sub", "find", "gsub", "gmatch", "match", "format", "len", "lower", "upper",
                  "rep", "reverse", "byte", "char", "dump"}
METAMETHODS = {"__index", "__newindex", "__call", "__eq", "__lt", "__le", "__concat", "__tostring",
               "__gc", "__mode", "__len", "__add", "__sub", "__mul", "__div", "__mod", "__pow",
               "__unm", "__metatable", "__pairs", "__ipairs"}
ENGINE_LOADERS = {"LoadScript", "LoadScriptSync", "ttDoSystemFile", "ttFixupLua51Script", "RunScript",
                  "DoScript", "ScriptLoad", "LoadSceneScript", "ExecuteScript", "LuaExecute",
                  "ScriptExecute", "GetScript", "StringToFunction", "Eval"}


def walk(f):
    yield f
    for p in f.protos:
        yield from walk(p)


def kstr(f, rk):
    if rk & 0x100:
        k = f.consts[rk & 0xFF]
        if isinstance(k, tuple) and k[0] == "S":
            return k[1]
    return None


def scan_function(f, out, defined_by_closure):
    env = L.env_upvals(f)
    reg = {}  # register -> ("G", name) | ("L", "lib.fn") | ("C", proto) | ("K", str)
    hist = out["ops"]
    is_main = f.parent is None
    nonenv_upvals = [i for i in range(len(f.upvals)) if i not in env]
    if not is_main:
        out["funcs_nonmain"] += 1
        if nonenv_upvals:
            out["funcs_capturing"] += 1
        if f.is_vararg:
            out["funcs_vararg_nonmain"] += 1
    depth = f.path.count("/")
    out["max_nesting"] = max(out["max_nesting"], depth)
    out["max_instr_per_func"] = max(out["max_instr_per_func"], len(f.code))
    out["max_stack"] = max(out["max_stack"], f.maxstack)
    for lv in f.locvars:
        if lv[0] and lv[0].startswith("("):
            out["internal_locals"][lv[0]] += 1
        if lv[0] == "_ENV":
            out["local_named__ENV"] += 1
    for k in f.consts:
        if isinstance(k, tuple) and k[0] == "S":
            s = k[1]
            if s in METAMETHODS:
                out["metamethod_consts"][s] += 1
        elif isinstance(k, float):
            if k == int(k):
                if abs(k) >= 16777216:
                    out["num_int_ge_2p24"] += 1
                    out["num_int_ge_2p24_samples"].add(int(k))
                else:
                    out["num_int_small"] += 1
            else:
                out["num_nonint"] += 1
    # basic-block starts: register tracking is linear, so reset it at every jump target
    targets = set()
    for pc, ins in enumerate(f.code):
        o, a_, b_, c_, bx_, sbx_ = L.dec(ins)
        nm = L.OPNAMES[o]
        if nm in ("JMP", "FORLOOP", "FORPREP", "TFORLOOP"):
            targets.add(pc + 1 + sbx_)
        elif nm in ("EQ", "LT", "LE", "TEST", "TESTSET", "LOADBOOL", "TFORCALL"):
            targets.add(pc + 2)
    for pc, ins in enumerate(f.code):
        op, a, b, c, bx, sbx = L.dec(ins)
        n = L.OPNAMES[op]
        hist[n] += 1
        if pc in targets:
            reg.clear()
        # clobber every register a multi-register op writes
        if n in ("LOADNIL", "VARARG", "TFORCALL", "FORPREP", "FORLOOP", "TFORLOOP"):
            for r in list(reg):
                if r >= a:
                    del reg[r]
        if n == "GETTABUP":
            if b in env:
                name = kstr(f, c)
                if name is None:
                    out["dyn_global_read_env"] += 1
                    reg.pop(a, None)
                else:
                    out["global_reads"][name] += 1
                    reg[a] = ("G", name)
            else:
                out["gettabup_nonenv"] += 1
                reg.pop(a, None)
        elif n == "SETTABUP":
            if a in env:
                name = kstr(f, b)
                if name is None:
                    out["dyn_global_write_env"] += 1
                else:
                    out["global_writes"][name] += 1
                    src = reg.get(c) if not (c & 0x100) else None
                    if src and src[0] == "C":
                        defined_by_closure.add(name)
            else:
                out["settabup_nonenv"] += 1
        elif n == "GETTABLE":
            src = reg.get(b)
            key = kstr(f, c)
            if src and src[0] == "G" and src[1] in LIBS:
                if key is None:
                    out["lib_dynamic_index"][src[1]] += 1
                    if src[1] == "_G":
                        out["dyn_global_read_G"] += 1
                    reg.pop(a, None)
                else:
                    out["lib_calls"][f"{src[1]}.{key}"] += 1
                    reg[a] = ("L", f"{src[1]}.{key}")
            else:
                reg.pop(a, None)
                if key is None:
                    out["gettable_regkey"] += 1
        elif n == "SETTABLE":
            src = reg.get(a)
            if src and src[0] == "G" and src[1] == "_G":
                if kstr(f, b) is None:
                    out["dyn_global_write_G"] += 1
                else:
                    out["global_writes_via_G"][kstr(f, b)] += 1
        elif n == "SELF":
            key = kstr(f, c)
            if key is not None:
                out["self_methods"][key] += 1
                if key in STRING_METHODS:
                    out["self_string_like"][key] += 1
            reg.pop(a, None)
            reg.pop(a + 1, None)
        elif n == "CLOSURE":
            reg[a] = ("C", f.protos[bx])
        elif n == "LOADK":
            k = f.consts[bx]
            if isinstance(k, tuple):
                reg[a] = ("K", k[1])
            else:
                reg.pop(a, None)
        elif n == "MOVE":
            if b in reg:
                reg[a] = reg[b]
            else:
                reg.pop(a, None)
        elif n in ("CALL", "TAILCALL"):
            callee = reg.get(a)
            nargs = b - 1 if b else None
            cname = None
            if callee and callee[0] in ("G", "L"):
                cname = callee[1]
                if callee[0] == "G" and (cname in BASE_FUNCS or cname in ENGINE_LOADERS):
                    out["base_calls"][cname] += 1
                if callee[0] == "G" and cname in ("pairs", "ipairs", "next"):
                    pass
            elif callee and callee[0] == "C":
                out["immediate_closure_call"] += 1
            else:
                out["calls_unresolved"] += 1
            out["calls_total"] += 1
            if n == "TAILCALL":
                out["tailcalls"] += 1
            if nargs is None:
                out["calls_multret_args"] += 1
            # function-valued arguments (callbacks handed to the callee)
            if cname is not None and nargs:
                for r in range(a + 1, a + 1 + nargs):
                    s = reg.get(r)
                    if s and s[0] == "C":
                        out["fn_arg_closure"][cname] += 1
                    elif s and s[0] == "G":
                        out["fn_arg_global"][(cname, s[1])] += 1
                    elif s and s[0] == "K":
                        out["str_args"][(cname, s[1])] += 1
            if cname in ("pairs", "ipairs", "next") or (cname and cname.startswith("table.")):
                pass
            # generic-for iterator source: CALL directly followed by JMP to TFORCALL
            if pc + 1 < len(f.code):
                op2, a2, b2, c2, bx2, sbx2 = L.dec(f.code[pc + 1])
                if L.OPNAMES[op2] == "JMP":
                    t = pc + 2 + sbx2
                    if 0 <= t < len(f.code) and L.OPNAMES[L.dec(f.code[t])[0]] == "TFORCALL":
                        out["generic_for_iter"][cname or "<expr>"] += 1
            for r in list(reg):
                if r >= a:
                    reg.pop(r, None)
        elif n == "JMP":
            if a:
                out["jmp_close_upvals"] += 1
            if sbx < 0:
                out["jmp_backward"] += 1
        elif n == "VARARG":
            if not is_main:
                out["vararg_op_nonmain"] += 1
            reg.pop(a, None)
        elif n == "SETUPVAL":
            if b in env:
                out["setupval_env"] += 1
            else:
                out["setupval_captured"] += 1
        elif n == "GETUPVAL":
            if b in env:
                out["getupval_env"] += 1
                reg[a] = ("G", "_ENV")
            else:
                reg.pop(a, None)
        elif n == "LOADKX" or n == "EXTRAARG":
            out["loadkx"] += 1
        elif n == "TFORCALL":
            pass
        else:
            if n not in ("EQ", "LT", "LE", "TEST", "FORLOOP", "FORPREP", "TFORLOOP", "RETURN", "SETLIST"):
                reg.pop(a, None)


def new_acc():
    return {
        "files": 0, "funcs": 0, "funcs_nonmain": 0, "instr": 0, "ops": Counter(),
        "funcs_capturing": 0, "funcs_vararg_nonmain": 0, "vararg_op_nonmain": 0,
        "max_nesting": 0, "max_instr_per_func": 0, "max_stack": 0,
        "internal_locals": Counter(), "local_named__ENV": 0, "metamethod_consts": Counter(),
        "num_int_ge_2p24": 0, "num_int_ge_2p24_samples": set(), "num_int_small": 0, "num_nonint": 0,
        "global_reads": Counter(), "global_writes": Counter(), "global_writes_via_G": Counter(),
        "dyn_global_read_env": 0, "dyn_global_write_env": 0, "dyn_global_read_G": 0,
        "dyn_global_write_G": 0, "gettabup_nonenv": 0, "settabup_nonenv": 0,
        "lib_calls": Counter(), "lib_dynamic_index": Counter(), "gettable_regkey": 0,
        "self_methods": Counter(), "self_string_like": Counter(), "base_calls": Counter(),
        "immediate_closure_call": 0, "calls_unresolved": 0, "calls_total": 0, "tailcalls": 0,
        "calls_multret_args": 0, "fn_arg_closure": Counter(), "fn_arg_global": Counter(),
        "str_args": Counter(), "generic_for_iter": Counter(), "jmp_close_upvals": 0,
        "jmp_backward": 0, "setupval_env": 0, "setupval_captured": 0, "getupval_env": 0,
        "loadkx": 0, "lineinfo_complete": 0, "locvars_total": 0, "debug_stripped_funcs": 0,
        "bytes": 0,
    }


def files_of(paths, flat=False):
    for p in paths:
        if os.path.isdir(p) and flat:
            for n in sorted(os.listdir(p)):
                if n.lower().endswith(".lua") and os.path.isfile(os.path.join(p, n)):
                    yield os.path.join(p, n)
        elif os.path.isdir(p):
            for root, _, names in os.walk(p):
                for n in sorted(names):
                    if n.lower().endswith(".lua"):
                        yield os.path.join(root, n)
        else:
            yield p


def main():
    args = sys.argv[1:]
    out_path = args[args.index("--out") + 1]
    tag = args[0]
    flat = "--flat" in args
    paths = [a for a in args[1:args.index("--out")] if a != "--flat"]
    acc = new_acc()
    per_file = {}
    defined = set()
    errors = []
    for fp in files_of(paths, flat):
        data = open(fp, "rb").read()
        if data[:4] != b"\x1bLua":
            errors.append((fp, "not bytecode"))
            continue
        try:
            main_f = L.load_chunk(data)
        except Exception as e:  # noqa
            errors.append((fp, str(e)))
            continue
        acc["files"] += 1
        acc["bytes"] += len(data)
        nf = ni = 0
        for f in walk(main_f):
            nf += 1
            ni += len(f.code)
            if len(f.lineinfo) == len(f.code):
                acc["lineinfo_complete"] += 1
            if not f.lineinfo and f.code:
                acc["debug_stripped_funcs"] += 1
            acc["locvars_total"] += len(f.locvars)
            scan_function(f, acc, defined)
        acc["funcs"] += nf
        acc["instr"] += ni
        per_file[os.path.relpath(fp, paths[0]) if os.path.isdir(paths[0]) else fp] = {"funcs": nf, "instr": ni}
    res = {}
    for k, v in acc.items():
        if isinstance(v, set):
            res[k] = sorted(v)[:40]
            res[k + "_count"] = len(v)
        elif isinstance(v, Counter):
            items = v.most_common()
            res[k] = {("|".join(map(str, kk)) if isinstance(kk, tuple) else kk): vv for kk, vv in items}
        else:
            res[k] = v
    res["script_defined_closure_globals"] = len(defined)
    res["tag"] = tag
    res["errors"] = errors
    res["per_file"] = per_file
    json.dump(res, open(out_path, "w"), indent=1, sort_keys=False)
    # short console summary
    print(tag, "files", acc["files"], "funcs", acc["funcs"], "instr", acc["instr"], "errors", len(errors))


if __name__ == "__main__":
    main()
