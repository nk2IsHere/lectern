"""Minimal Lua 5.2 bytecode (lundump.c format 0) parser for Telltale MCSM chunks.

Header expected: 1B 4C 75 61 52 00 01 04 04 04 04 00 19 93 0D 0A 1A 0A
  little-endian, int/size_t/Instruction = 4 bytes, lua_Number = 4-byte float.
Only parses; never executes anything.
"""
import struct

HEADER = bytes.fromhex("1B4C7561520001040404040019930D0A1A0A")

OPNAMES = [
    "MOVE", "LOADK", "LOADKX", "LOADBOOL", "LOADNIL", "GETUPVAL", "GETTABUP",
    "GETTABLE", "SETTABUP", "SETUPVAL", "SETTABLE", "NEWTABLE", "SELF", "ADD",
    "SUB", "MUL", "DIV", "MOD", "POW", "UNM", "NOT", "LEN", "CONCAT", "JMP",
    "EQ", "LT", "LE", "TEST", "TESTSET", "CALL", "TAILCALL", "RETURN",
    "FORLOOP", "FORPREP", "TFORCALL", "TFORLOOP", "SETLIST", "CLOSURE",
    "VARARG", "EXTRAARG",
]
OP = {n: i for i, n in enumerate(OPNAMES)}


class Func:
    __slots__ = ("linedefined", "lastlinedefined", "numparams", "is_vararg",
                 "maxstack", "code", "consts", "protos", "upvals", "source",
                 "lineinfo", "locvars", "upvalnames", "parent", "path")

    def __repr__(self):
        return f"<Func {self.path} lines {self.linedefined}-{self.lastlinedefined}>"


class Reader:
    def __init__(self, data):
        self.d = data
        self.p = 0

    def byte(self):
        b = self.d[self.p]
        self.p += 1
        return b

    def int(self):
        v = struct.unpack_from("<i", self.d, self.p)[0]
        self.p += 4
        return v

    def u32(self):
        v = struct.unpack_from("<I", self.d, self.p)[0]
        self.p += 4
        return v

    def float(self):
        v = struct.unpack_from("<f", self.d, self.p)[0]
        self.p += 4
        return v

    def string(self):
        n = self.u32()
        if n == 0:
            return None
        s = self.d[self.p:self.p + n]
        self.p += n
        if s[-1:] != b"\x00":
            raise ValueError(f"string without trailing NUL at {self.p}")
        return s[:-1].decode("latin-1")


def load_function(r, parent=None, path="main"):
    f = Func()
    f.parent = parent
    f.path = path
    f.linedefined = r.int()
    f.lastlinedefined = r.int()
    f.numparams = r.byte()
    f.is_vararg = r.byte()
    f.maxstack = r.byte()
    n = r.int()
    f.code = list(struct.unpack_from(f"<{n}I", r.d, r.p))
    r.p += 4 * n
    n = r.int()
    consts = []
    for _ in range(n):
        t = r.byte()
        if t == 0:
            consts.append(None)
        elif t == 1:
            consts.append(bool(r.byte()))
        elif t == 3:
            consts.append(r.float())
        elif t == 4:
            consts.append(("S", r.string()))
        else:
            raise ValueError(f"bad constant type {t} at {r.p}")
    f.consts = consts
    n = r.int()
    f.protos = []
    for i in range(n):
        f.protos.append(load_function(r, f, f"{path}/{i}"))
    n = r.int()
    f.upvals = [(r.byte(), r.byte()) for _ in range(n)]
    f.source = r.string()
    n = r.int()
    f.lineinfo = [r.int() for _ in range(n)]
    n = r.int()
    f.locvars = [(r.string(), r.int(), r.int()) for _ in range(n)]
    n = r.int()
    f.upvalnames = [r.string() for _ in range(n)]
    return f


def load_chunk(data):
    if data[:18] != HEADER:
        raise ValueError("not a Lua 5.2 (4-byte float) chunk: " + data[:18].hex())
    r = Reader(data)
    r.p = 18
    main = load_function(r)
    if r.p != len(data):
        raise ValueError(f"trailing bytes: consumed {r.p} of {len(data)}")
    return main


def walk(f):
    yield f
    for p in f.protos:
        yield from walk(p)


def env_upvals(f):
    """Set of upvalue indices of f that refer to the chunk's _ENV.

    Uses upvalue names when present; otherwise resolves instack/idx chains up
    to the main chunk's upvalue 0 (which the loader binds to _ENV).
    """
    res = set()
    for i, (instack, idx) in enumerate(f.upvals):
        name = f.upvalnames[i] if i < len(f.upvalnames) else None
        if name is not None:
            if name == "_ENV":
                res.add(i)
            continue
        if f.parent is None:
            if i == 0:
                res.add(i)
        elif instack == 0 and idx in env_upvals(f.parent):
            res.add(i)
    return res


def dec(i):
    op = i & 0x3F
    a = (i >> 6) & 0xFF
    c = (i >> 14) & 0x1FF
    b = (i >> 23) & 0x1FF
    bx = (i >> 14) & 0x3FFFF
    sbx = bx - 131071
    return op, a, b, c, bx, sbx


def kstr(f, rk):
    """String constant for an RK operand, else None."""
    if rk & 0x100:
        k = f.consts[rk & 0xFF]
        if isinstance(k, tuple) and k[0] == "S":
            return k[1]
    return None


def kstr_bx(f, bx):
    k = f.consts[bx]
    if isinstance(k, tuple) and k[0] == "S":
        return k[1]
    return None
