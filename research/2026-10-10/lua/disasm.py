"""Tiny Lua 5.2 disassembler (luac -l style) for the 4-byte-float MCSM chunks.
usage: python3 -I disasm.py <file.lua> [--no-strings-redact]
String constants longer than 60 chars are redacted (may be dialog text)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luac52 as L

REDACT = "--no-strings-redact" not in sys.argv


def kfmt(k):
    if isinstance(k, tuple):
        s = k[1]
        if s is None:
            return "nil-string"
        if REDACT and len(s) > 60:
            return f'"<{len(s)} chars>"'
        return '"' + s + '"'
    return repr(k)


def rk(f, x):
    return kfmt(f.consts[x & 0xFF]) if x & 0x100 else f"R{x}"


def dis(f):
    print(f"\nfunction {f.path} <{f.source}:{f.linedefined},{f.lastlinedefined}> params={f.numparams} vararg={f.is_vararg} stack={f.maxstack}")
    print("  upvalues:", [(f.upvalnames[i] if i < len(f.upvalnames) else None, iv) for i, iv in enumerate(f.upvals)])
    print("  locals:", [lv[0] for lv in f.locvars])
    for pc, ins in enumerate(f.code):
        op, a, b, c, bx, sbx = L.dec(ins)
        n = L.OPNAMES[op]
        line = f.lineinfo[pc] if pc < len(f.lineinfo) else "?"
        if n == "GETTABUP":
            s = f"R{a} = U{b}[{rk(f, c)}]"
        elif n == "SETTABUP":
            s = f"U{a}[{rk(f, b)}] = {rk(f, c)}"
        elif n == "GETTABLE":
            s = f"R{a} = R{b}[{rk(f, c)}]"
        elif n == "SETTABLE":
            s = f"R{a}[{rk(f, b)}] = {rk(f, c)}"
        elif n == "SELF":
            s = f"R{a+1} = R{b}; R{a} = R{b}[{rk(f, c)}]"
        elif n in ("LOADK",):
            s = f"R{a} = {kfmt(f.consts[bx])}"
        elif n == "CALL":
            s = f"R{a}(nargs={b-1 if b else 'top'}) nres={c-1 if c else 'multi'}"
        elif n == "CLOSURE":
            s = f"R{a} = closure {f.path}/{bx}"
        elif n in ("JMP", "FORLOOP", "FORPREP", "TFORLOOP"):
            s = f"A={a} -> {pc+1+sbx}"
        elif n in ("EQ", "LT", "LE"):
            s = f"{a} {rk(f, b)} {rk(f, c)}"
        else:
            s = f"A={a} B={b} C={c}"
        print(f"  [{pc:3}] line {line:>4} {n:9} {s}")
    for p in f.protos:
        dis(p)


dis(L.load_chunk(open(sys.argv[1], "rb").read()))
