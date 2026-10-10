"""Pseudo-decompiler for MCSM Lua 5.2 (4-byte float) chunks: turns bytecode into
readable goto-style pseudo-Lua (calls with reconstructed arguments, assignments,
conditions, labels). Research aid only; it never executes anything.

usage: python3 -I pseudo.py <file.lua> [name-substring ...]
  With name filters, only functions whose resolved name contains one of them
  are printed. Output goes to stdout; redirect it off-repo (it is game-derived).
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lua"))
import luac52 as L

ARITH = {"ADD": "+", "SUB": "-", "MUL": "*", "DIV": "/", "MOD": "%", "POW": "^"}


def kfmt(k):
    if isinstance(k, tuple):
        s = k[1]
        if s is None:
            return '""'
        return repr(s).replace("'", '"') if '"' not in s else repr(s)
    if k is None:
        return "nil"
    if isinstance(k, bool):
        return "true" if k else "false"
    if isinstance(k, float) and k == int(k):
        return str(int(k))
    return repr(k)


def ident(k):
    if isinstance(k, tuple) and k[1] and k[1].replace("_", "a").isalnum() and not k[1][0].isdigit():
        return k[1]
    return None


def name_protos(f, names, prefix=""):
    """Resolve a display name for each child proto from the store after CLOSURE."""
    env = L.env_upvals(f)
    for pc, ins in enumerate(f.code):
        op, a, b, c, bx, sbx = L.dec(ins)
        if L.OPNAMES[op] != "CLOSURE":
            continue
        child = f.protos[bx]
        nm = None
        for pc2 in range(pc + 1, min(pc + 6, len(f.code))):
            op2, a2, b2, c2, _, _ = L.dec(f.code[pc2])
            n2 = L.OPNAMES[op2]
            if n2 == "SETTABUP" and c2 == a and b2 & 0x100:
                k = f.consts[b2 & 0xFF]
                nm = (k[1] if isinstance(k, tuple) else str(k)) if a2 in env else f"upv.{k[1] if isinstance(k, tuple) else k}"
                break
            if n2 == "SETTABLE" and c2 == a and b2 & 0x100:
                k = f.consts[b2 & 0xFF]
                nm = f"{prefix or '?'}.{k[1] if isinstance(k, tuple) else k}"
                break
        if nm is None:
            loc = local_name(f, a, pc + 1)
            nm = f"local {loc}" if loc else f"<anon {child.path}>"
        if names.get(id(f)) and not nm.startswith(("local", "<anon")) and "." not in nm:
            pass
        names[id(child)] = nm
        name_protos(child, names, nm)


def active_locals(f, pc):
    return [lv[0] for lv in f.locvars if lv[1] <= pc < lv[2]]


def local_name(f, reg, pc):
    act = active_locals(f, pc)
    return act[reg] if reg < len(act) else None


class Dec:
    def __init__(self, f, names):
        self.f = f
        self.names = names
        self.env = L.env_upvals(f)
        self.out = []
        self.expr = {}
        self.tables = {}
        self.top = None

    def upname(self, i):
        if i < len(self.f.upvalnames) and self.f.upvalnames[i]:
            return self.f.upvalnames[i]
        return f"upv{i}"

    def R(self, r, pc):
        nm = local_name(self.f, r, pc)
        if nm:
            return nm
        if r in self.tables:
            return "{" + ", ".join(self.tables[r]) + "}"
        return self.expr.get(r, f"r{r}")

    def RK(self, x, pc):
        return kfmt(self.f.consts[x & 0xFF]) if x & 0x100 else self.R(x, pc)

    def index(self, base, key_rk, pc):
        if key_rk & 0x100:
            idn = ident(self.f.consts[key_rk & 0xFF])
            if idn:
                return f"{base}.{idn}"
        return f"{base}[{self.RK(key_rk, pc)}]"

    def write(self, a, val, pc, line):
        self.tables.pop(a, None)
        nm = local_name(self.f, a, pc + 1)
        if nm:
            decl = "local " if not any(lv[0] == nm and lv[1] <= pc for lv in self.f.locvars if lv[1] <= pc < lv[2]) else ""
            self.emit(pc, line, f"{decl}{nm} = {val}")
            self.expr[a] = nm
        else:
            self.expr[a] = val

    def emit(self, pc, line, s):
        self.out.append((pc, line, s))

    def run(self):
        f = self.f
        targets = set()
        code = [L.dec(i) for i in f.code]
        for pc, (op, a, b, c, bx, sbx) in enumerate(code):
            n = L.OPNAMES[op]
            if n in ("JMP", "FORPREP", "FORLOOP", "TFORLOOP"):
                targets.add(pc + 1 + sbx)
        skip = set()
        for pc, (op, a, b, c, bx, sbx) in enumerate(code):
            if pc in skip:
                continue
            n = L.OPNAMES[op]
            line = f.lineinfo[pc] if pc < len(f.lineinfo) else 0
            if pc in targets:
                self.emit(pc, line, f"::L{pc}::")
            # locals that become active here whose value was built in a temp
            # (e.g. `local t = {..}` finishes its constructor before startpc)
            act = [lv for lv in f.locvars if lv[1] <= pc < lv[2]]
            for reg, lv in enumerate(act):
                if lv[1] == pc and pc > 0 and self.expr.get(reg) != lv[0]:
                    if reg in self.tables:
                        val = "{" + ", ".join(self.tables.pop(reg)) + "}"
                    else:
                        val = self.expr.get(reg)
                    if val is not None:
                        self.emit(pc, line, f"local {lv[0]} = {val}")
                    self.expr[reg] = lv[0]
            nxt = code[pc + 1] if pc + 1 < len(code) else None
            jtarget = (pc + 2 + nxt[5]) if nxt and L.OPNAMES[nxt[0]] == "JMP" else None
            if n == "MOVE":
                self.write(a, self.R(b, pc), pc, line)
            elif n == "LOADK":
                self.write(a, kfmt(f.consts[bx]), pc, line)
            elif n == "LOADBOOL":
                self.write(a, "true" if b else "false", pc, line)
                if c:
                    self.emit(pc, line, f"-- (skip next)")
            elif n == "LOADNIL":
                for r in range(a, a + b + 1):
                    self.write(r, "nil", pc, line)
            elif n == "GETUPVAL":
                self.write(a, self.upname(b), pc, line)
            elif n == "GETTABUP":
                if b in self.env and c & 0x100:
                    k = f.consts[c & 0xFF]
                    self.write(a, k[1] if isinstance(k, tuple) else kfmt(k), pc, line)
                else:
                    self.write(a, self.index(self.upname(b), c, pc), pc, line)
            elif n == "GETTABLE":
                self.write(a, self.index(self.R(b, pc), c, pc), pc, line)
            elif n == "SETTABUP":
                tgt = (f.consts[b & 0xFF][1] if b & 0x100 and isinstance(f.consts[b & 0xFF], tuple) else self.RK(b, pc)) \
                    if a in self.env else self.index(self.upname(a), b, pc)
                self.emit(pc, line, f"{tgt} = {self.RK(c, pc)}")
            elif n == "SETUPVAL":
                self.emit(pc, line, f"{self.upname(b)} = {self.R(a, pc)}")
            elif n == "SETTABLE":
                if a in self.tables and not local_name(f, a, pc):
                    if b & 0x100 and ident(f.consts[b & 0xFF]):
                        self.tables[a].append(f"{ident(f.consts[b & 0xFF])} = {self.RK(c, pc)}")
                    else:
                        self.tables[a].append(f"[{self.RK(b, pc)}] = {self.RK(c, pc)}")
                else:
                    self.emit(pc, line, f"{self.index(self.R(a, pc), b, pc)} = {self.RK(c, pc)}")
            elif n == "NEWTABLE":
                self.write(a, "{}", pc, line)
                if not local_name(f, a, pc + 1):
                    self.tables[a] = []
            elif n == "SELF":
                obj = self.R(b, pc)
                meth = self.RK(c, pc).strip('"')
                self.expr[a + 1] = obj
                self.expr[a] = f"{obj}:{meth}"
                self.tables.pop(a, None); self.tables.pop(a + 1, None)
                self.expr[("self", a)] = True
            elif n in ARITH:
                self.write(a, f"({self.RK(b, pc)} {ARITH[n]} {self.RK(c, pc)})", pc, line)
            elif n == "UNM":
                self.write(a, f"-{self.R(b, pc)}", pc, line)
            elif n == "NOT":
                self.write(a, f"not {self.R(b, pc)}", pc, line)
            elif n == "LEN":
                self.write(a, f"#{self.R(b, pc)}", pc, line)
            elif n == "CONCAT":
                self.write(a, " .. ".join(self.R(r, pc) for r in range(b, c + 1)), pc, line)
            elif n == "JMP":
                self.emit(pc, line, f"goto L{pc + 1 + sbx}")
            elif n in ("EQ", "LT", "LE"):
                sym = {"EQ": ("==", "~="), "LT": ("<", ">="), "LE": ("<=", ">")}[n]
                cond = f"{self.RK(b, pc)} {sym[0] if a else sym[1]} {self.RK(c, pc)}"
                if jtarget is not None:
                    self.emit(pc, line, f"if {cond} then goto L{jtarget}")
                    skip.add(pc + 1)
                else:
                    self.emit(pc, line, f"if not ({cond}) then skip-next")
            elif n == "TEST":
                v = self.R(a, pc)
                cond = v if c else f"not {v}"
                if jtarget is not None:
                    self.emit(pc, line, f"if {cond} then goto L{jtarget}")
                    skip.add(pc + 1)
                else:
                    self.emit(pc, line, f"if not ({cond}) then skip-next")
            elif n == "TESTSET":
                v = self.R(b, pc)
                cond = v if c else f"not {v}"
                self.emit(pc, line, f"if {cond} then (r{a} = {v}; goto L{jtarget})")
                self.expr[a] = f"({v} and/or ...)"
                if jtarget is not None:
                    skip.add(pc + 1)
            elif n in ("CALL", "TAILCALL"):
                fn = self.R(a, pc)
                is_self = self.expr.pop(("self", a), False)
                if b == 0:
                    last = self.top if self.top is not None else a + 1
                    regs = list(range(a + 1, last + 1))
                else:
                    regs = list(range(a + 1, a + b))
                args = [self.R(r, pc) for r in regs]
                if is_self and args:
                    args = args[1:]
                call = f"{fn}({', '.join(args)})"
                for r in regs:
                    self.tables.pop(r, None)
                if n == "TAILCALL":
                    self.emit(pc, line, f"return {call}")
                elif c == 1:
                    self.emit(pc, line, call)
                elif c == 2:
                    self.write(a, call, pc, line)
                    if not local_name(f, a, pc + 1):
                        # keep call visible even if its result is used later
                        self.emit(pc, line, f"r{a} := {call}")
                        self.expr[a] = f"r{a}"
                elif c == 0:
                    self.expr[a] = call
                    self.top = a
                else:
                    outs = [local_name(f, r, pc + 1) or f"r{r}" for r in range(a, a + c - 1)]
                    self.emit(pc, line, f"{', '.join(outs)} = {call}")
                    for i, r in enumerate(range(a, a + c - 1)):
                        self.expr[r] = outs[i]
                if c != 0:
                    self.top = None
            elif n == "RETURN":
                if b == 1:
                    self.emit(pc, line, "return")
                elif b == 0:
                    last = self.top if self.top is not None else a
                    self.emit(pc, line, "return " + ", ".join(self.R(r, pc) for r in range(a, last + 1)))
                else:
                    self.emit(pc, line, "return " + ", ".join(self.R(r, pc) for r in range(a, a + b - 1)))
            elif n == "FORPREP":
                v = local_name(f, a + 3, pc + 1) or f"r{a+3}"
                self.emit(pc, line, f"for {v} = {self.R(a, pc)}, {self.R(a+1, pc)}, {self.R(a+2, pc)} do  -- body until L{pc + 1 + sbx}")
            elif n == "FORLOOP":
                self.emit(pc, line, f"end-for (loop to L{pc + 1 + sbx})")
            elif n == "TFORCALL":
                vs = [local_name(f, r, pc + 1) or f"r{r}" for r in range(a + 3, a + 3 + c)]
                self.emit(pc, line, f"for {', '.join(vs)} in {self.R(a, pc)}, {self.R(a+1, pc)}, {self.R(a+2, pc)}")
                for i, r in enumerate(range(a + 3, a + 3 + c)):
                    self.expr[r] = vs[i]
            elif n == "TFORLOOP":
                self.emit(pc, line, f"end-for-in (loop to L{pc + 1 + sbx})")
            elif n == "SETLIST":
                cnt = b if b else ((self.top or a) - a)
                items = [self.R(r, pc) for r in range(a + 1, a + 1 + cnt)]
                if a in self.tables:
                    self.tables[a].extend(items)
                else:
                    self.emit(pc, line, f"{self.R(a, pc)}[...] = {{{', '.join(items)}}}")
                self.top = None
            elif n == "CLOSURE":
                child = f.protos[bx]
                self.write(a, f"function[{self.names.get(id(child), child.path)} @{child.linedefined}]", pc, line)
            elif n == "VARARG":
                self.write(a, "...", pc, line)
                if b == 0:
                    self.top = a
            else:
                self.emit(pc, line, f"-- {n} A={a} B={b} C={c}")
        return self.out


def dump(f, names, filters, depth=0):
    nm = names.get(id(f), "main chunk")
    if not filters or any(x.lower() in nm.lower() for x in filters):
        params = [lv[0] for lv in f.locvars[:f.numparams]]
        print(f"\n=== {nm}({', '.join(params)}{', ...' if f.is_vararg else ''})  [{f.path} lines {f.linedefined}-{f.lastlinedefined}]")
        ups = [u for u in f.upvalnames if u and u != "_ENV"]
        if ups:
            print(f"    upvalues: {', '.join(ups)}")
        lastline = None
        for pc, line, s in Dec(f, names).run():
            tag = f"{line:5}" if line != lastline else "     "
            lastline = line
            ind = "  " if not s.startswith("::") else ""
            print(f"{tag} {ind}{s}")
    for p in f.protos:
        dump(p, names, filters, depth + 1)


def main():
    path = sys.argv[1]
    filters = sys.argv[2:]
    f = L.load_chunk(open(path, "rb").read())
    names = {}
    name_protos(f, names)
    print(f"-- {os.path.basename(path)} source={f.source}")
    dump(f, names, filters)


if __name__ == "__main__":
    main()
