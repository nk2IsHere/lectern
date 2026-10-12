"""Static module closure over require/LoadScript/dofile calls with constant string
arguments, for sizing the scripts a slice must execute. Parses only.

usage: python3 -I module_closure.py <lua dir (winners)> <root.lua>... [--main-only]
  --main-only: follow only loads made by main chunks (module load time), not those
  inside functions (which run only when called).
Prints the closure with per-file function/instruction counts and totals.
"""
import sys, os
from collections import deque
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "lua"))
import luac52 as L

LOADERS = {"require", "LoadScript", "dofile", "LoadScriptSync"}


def loads_of(f, main_only):
    out = []
    for fn in L.walk(f):
        if main_only and fn.parent is not None:
            continue
        env = L.env_upvals(fn)
        reg = {}
        for pc, ins in enumerate(fn.code):
            op, a, b, c, bx, sbx = L.dec(ins)
            n = L.OPNAMES[op]
            if n == "GETTABUP" and b in env:
                reg[a] = ("G", L.kstr(fn, c))
            elif n == "LOADK":
                k = fn.consts[bx]
                reg[a] = ("K", k[1] if isinstance(k, tuple) else None)
            elif n == "CALL":
                g = reg.get(a)
                if g and g[0] == "G" and g[1] in LOADERS:
                    arg = reg.get(a + 1)
                    out.append((g[1], arg[1] if arg and arg[0] == "K" else None))
                for r in list(reg):
                    if r >= a:
                        del reg[r]
            elif n not in ("EQ", "LT", "LE", "TEST", "JMP", "RETURN", "FORLOOP", "TFORLOOP", "SETTABUP",
                           "SETTABLE", "SETUPVAL", "SETLIST"):
                reg.pop(a, None)
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    main_only = "--main-only" in sys.argv
    d, roots = args[0], args[1:]
    files = {n.lower(): n for n in os.listdir(d) if n.lower().endswith(".lua")}
    seen, order, dynamic, missing = set(), [], 0, set()
    q = deque(r.lower() for r in roots)
    while q:
        name = q.popleft()
        if name in seen:
            continue
        seen.add(name)
        real = files.get(name)
        if not real:
            missing.add(name)
            continue
        f = L.load_chunk(open(os.path.join(d, real), "rb").read())
        fs = list(L.walk(f))
        order.append((real, len(fs), sum(len(x.code) for x in fs)))
        for kind, arg in loads_of(f, main_only):
            if arg is None:
                dynamic += 1
                continue
            a = arg.lower()
            if not a.endswith(".lua"):
                a += ".lua"
            q.append(a)
    tf = sum(o[1] for o in order)
    ti = sum(o[2] for o in order)
    for o in order:
        print("%-40s funcs %5d instr %6d" % o)
    print("TOTAL files %d funcs %d instr %d; dynamic (non-constant) loads %d; missing %s"
          % (len(order), tf, ti, dynamic, sorted(missing)))


if __name__ == "__main__":
    main()
