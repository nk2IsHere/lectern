"""Annotated Lua 5.2 disassembler for the 4-byte-float MCSM chunks (composer RE).
Resolves RK operands, upvalue names, and prints Lua-ish semantics per op so
hand-decompiling is mechanical.
usage: python3 -I disasm2.py <file.lua>"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lua"))
import luac52 as L


def kfmt(k):
    if isinstance(k, tuple):
        s = k[1]
        return "nil-string" if s is None else '"' + s + '"'
    if isinstance(k, float):
        return repr(k)
    return repr(k)


def rk(f, x):
    return kfmt(f.consts[x & 0xFF]) if x & 0x100 else f"R{x}"


def uv(f, i):
    return f.upvalnames[i] if i < len(f.upvalnames) and f.upvalnames[i] else f"U{i}"


ARITH = {"ADD": "+", "SUB": "-", "MUL": "*", "DIV": "/", "MOD": "%", "POW": "^"}


def dis(f):
    print(f"\nfunction {f.path} <lines {f.linedefined},{f.lastlinedefined}> params={f.numparams} vararg={f.is_vararg}")
    print("  upvalues:", [uv(f, i) for i in range(len(f.upvals))])
    print("  locals:", [(lv[0], lv[1], lv[2]) for lv in f.locvars])
    for pc, ins in enumerate(f.code):
        op, a, b, c, bx, sbx = L.dec(ins)
        n = L.OPNAMES[op]
        line = f.lineinfo[pc] if pc < len(f.lineinfo) else "?"
        if n == "MOVE":
            s = f"R{a} = R{b}"
        elif n == "LOADK":
            s = f"R{a} = {kfmt(f.consts[bx])}"
        elif n == "LOADBOOL":
            s = f"R{a} = {bool(b)}" + ("; pc++" if c else "")
        elif n == "LOADNIL":
            s = f"R{a}..R{a+b} = nil"
        elif n == "GETUPVAL":
            s = f"R{a} = {uv(f, b)}"
        elif n == "SETUPVAL":
            s = f"{uv(f, b)} = R{a}"
        elif n == "GETTABUP":
            s = f"R{a} = {uv(f, b)}[{rk(f, c)}]"
        elif n == "SETTABUP":
            s = f"{uv(f, a)}[{rk(f, b)}] = {rk(f, c)}"
        elif n == "GETTABLE":
            s = f"R{a} = R{b}[{rk(f, c)}]"
        elif n == "SETTABLE":
            s = f"R{a}[{rk(f, b)}] = {rk(f, c)}"
        elif n == "NEWTABLE":
            s = f"R{a} = {{}}"
        elif n == "SELF":
            s = f"R{a+1} = R{b}; R{a} = R{b}[{rk(f, c)}]"
        elif n in ARITH:
            s = f"R{a} = {rk(f, b)} {ARITH[n]} {rk(f, c)}"
        elif n == "UNM":
            s = f"R{a} = -R{b}"
        elif n == "NOT":
            s = f"R{a} = not R{b}"
        elif n == "LEN":
            s = f"R{a} = #R{b}"
        elif n == "CONCAT":
            s = f"R{a} = R{b} .. ... .. R{c}"
        elif n == "JMP":
            s = f"goto {pc+1+sbx}" + (f" (close >= R{a-1})" if a else "")
        elif n in ("EQ", "LT", "LE"):
            sym = {"EQ": "==", "LT": "<", "LE": "<="}[n]
            # if ((B op C) ~= A) then pc++  => next JMP taken when (B op C) == A
            s = f"if ({rk(f, b)} {sym} {rk(f, c)}) {'~=' if a else '=='} true then skip-next  [jump taken iff {'' if a else 'not '}({rk(f, b)} {sym} {rk(f, c)})]"
        elif n == "TEST":
            s = f"jump-next taken iff {'not ' if c else ''}R{a} is truthy  (i.e. continue iff {'' if c else 'not '}R{a})"
            s = f"if {'' if c else 'not '}R{a} then (take next JMP) else skip it"
        elif n == "TESTSET":
            s = f"if {'' if c else 'not '}R{b} then R{a}=R{b}, take next JMP else skip"
        elif n == "CALL":
            args = f"R{a+1}..R{a+b-1}" if b > 1 else ("" if b == 1 else f"R{a+1}..top")
            res = f"R{a}..R{a+c-2} = " if c > 1 else ("" if c == 1 else "top = ")
            s = f"{res}R{a}({args})"
        elif n == "TAILCALL":
            s = f"return R{a}(R{a+1}..)"
        elif n == "RETURN":
            s = "return " + (", ".join(f"R{i}" for i in range(a, a + b - 1)) if b >= 1 else f"R{a}..top")
        elif n == "FORLOOP":
            s = f"R{a}+=R{a+2}; if R{a} <?= R{a+1} then {{ goto {pc+1+sbx}; R{a+3}=R{a} }}"
        elif n == "FORPREP":
            s = f"R{a}-=R{a+2}; goto {pc+1+sbx}"
        elif n == "TFORCALL":
            s = f"R{a+3}..R{a+2+c} = R{a}(R{a+1}, R{a+2})"
        elif n == "TFORLOOP":
            s = f"if R{a+1} ~= nil then {{ R{a}=R{a+1}; goto {pc+1+sbx} }}"
        elif n == "SETLIST":
            s = f"R{a}[...] = R{a+1}..R{a+b} (block {c})"
        elif n == "CLOSURE":
            s = f"R{a} = closure {f.path}/{bx}"
        elif n == "VARARG":
            s = f"R{a}.. = ..."
        else:
            s = f"A={a} B={b} C={c} Bx={bx}"
        print(f"  [{pc:3}] L{line:>4} {n:9} {s}")
    for p in f.protos:
        dis(p)


dis(L.load_chunk(open(sys.argv[1], "rb").read()))
