"""Small Lua 5.2 source parser (full statement/expression grammar) producing a
tuple AST, used to characterise Lua text embedded in game data. Research aid.

parse(text) -> ("block", [stmts]) or raises LuaSyntaxError.
"""
import re

KEYWORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if",
            "in", "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"}


class LuaSyntaxError(Exception):
    pass


TOKEN_RE = re.compile(r"""
    (?P<ws>\s+)
  | (?P<lcomment>--\[(?P<leq>=*)\[.*?\](?P=leq)\])
  | (?P<comment>--[^\n]*)
  | (?P<lstring>\[(?P<seq>=*)\[.*?\](?P=seq)\])
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<number>0[xX][0-9a-fA-F.]+(?:[pP][+-]?\d+)?|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?)
  | (?P<string>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')
  | (?P<op>\.\.\.|\.\.|==|~=|<=|>=|::|[-+*/%^\#<>=(){}\[\];:,.])
""", re.S | re.X)


def tokenize(src):
    pos = 0
    out = []
    while pos < len(src):
        m = TOKEN_RE.match(src, pos)
        if not m:
            raise LuaSyntaxError(f"bad character {src[pos]!r} at {pos}")
        pos = m.end()
        kind = m.lastgroup
        if kind in ("ws", "comment", "lcomment"):
            continue
        if kind in ("leq", "seq"):
            kind = "lstring"
        t = m.group(0)
        if kind == "name" and t in KEYWORDS:
            out.append(("kw", t))
        elif kind == "lstring":
            out.append(("string", t))
        else:
            out.append((kind, t))
    out.append(("eof", ""))
    return out


BINPRI = {"or": (1, 1), "and": (2, 2), "<": (3, 3), ">": (3, 3), "<=": (3, 3), ">=": (3, 3), "~=": (3, 3),
          "==": (3, 3), "..": (9, 8), "+": (10, 10), "-": (10, 10), "*": (11, 11), "/": (11, 11),
          "%": (11, 11), "^": (14, 13)}
UNARY_PRI = 12


class Parser:
    def __init__(self, src):
        self.t = tokenize(src)
        self.i = 0

    def peek(self, k=0):
        return self.t[self.i + k]

    def check(self, kind, val=None):
        tk = self.peek()
        return tk[0] == kind and (val is None or tk[1] == val)

    def accept(self, kind, val=None):
        if self.check(kind, val):
            self.i += 1
            return self.t[self.i - 1]
        return None

    def expect(self, kind, val=None):
        tk = self.accept(kind, val)
        if tk is None:
            raise LuaSyntaxError(f"expected {val or kind}, got {self.peek()}")
        return tk

    def block_end(self):
        tk = self.peek()
        return tk[0] == "eof" or (tk[0] == "kw" and tk[1] in ("end", "else", "elseif", "until"))

    def block(self):
        stmts = []
        while not self.block_end():
            if self.check("kw", "return"):
                self.i += 1
                exprs = []
                if not self.block_end() and not self.check("op", ";"):
                    exprs = self.exprlist()
                self.accept("op", ";")
                stmts.append(("return", exprs))
                break
            s = self.statement()
            if s is not None:
                stmts.append(s)
        return ("block", stmts)

    def statement(self):
        if self.accept("op", ";"):
            return None
        if self.accept("op", "::"):
            n = self.expect("name")[1]
            self.expect("op", "::")
            return ("label", n)
        if self.accept("kw", "break"):
            return ("break",)
        if self.accept("kw", "goto"):
            return ("goto", self.expect("name")[1])
        if self.accept("kw", "do"):
            b = self.block()
            self.expect("kw", "end")
            return ("do", b)
        if self.accept("kw", "while"):
            c = self.expr()
            self.expect("kw", "do")
            b = self.block()
            self.expect("kw", "end")
            return ("while", c, b)
        if self.accept("kw", "repeat"):
            b = self.block()
            self.expect("kw", "until")
            return ("repeat", b, self.expr())
        if self.accept("kw", "if"):
            arms = []
            c = self.expr()
            self.expect("kw", "then")
            arms.append((c, self.block()))
            els = None
            while True:
                if self.accept("kw", "elseif"):
                    c = self.expr()
                    self.expect("kw", "then")
                    arms.append((c, self.block()))
                elif self.accept("kw", "else"):
                    els = self.block()
                    self.expect("kw", "end")
                    break
                else:
                    self.expect("kw", "end")
                    break
            return ("if", arms, els)
        if self.accept("kw", "for"):
            n1 = self.expect("name")[1]
            if self.accept("op", "="):
                a = self.expr()
                self.expect("op", ",")
                b = self.expr()
                c = self.expr() if self.accept("op", ",") else None
                self.expect("kw", "do")
                body = self.block()
                self.expect("kw", "end")
                return ("fornum", n1, a, b, c, body)
            names = [n1]
            while self.accept("op", ","):
                names.append(self.expect("name")[1])
            self.expect("kw", "in")
            exprs = self.exprlist()
            self.expect("kw", "do")
            body = self.block()
            self.expect("kw", "end")
            return ("forin", names, exprs, body)
        if self.accept("kw", "function"):
            name = [self.expect("name")[1]]
            method = False
            while self.accept("op", "."):
                name.append(self.expect("name")[1])
            if self.accept("op", ":"):
                name.append(self.expect("name")[1])
                method = True
            return ("funcstat", ".".join(name), method, self.funcbody())
        if self.accept("kw", "local"):
            if self.accept("kw", "function"):
                n = self.expect("name")[1]
                return ("localfunc", n, self.funcbody())
            names = [self.expect("name")[1]]
            while self.accept("op", ","):
                names.append(self.expect("name")[1])
            exprs = self.exprlist() if self.accept("op", "=") else []
            return ("local", names, exprs)
        # exprstat
        e = self.suffixedexp()
        if self.check("op", "=") or self.check("op", ","):
            targets = [e]
            while self.accept("op", ","):
                targets.append(self.suffixedexp())
            self.expect("op", "=")
            return ("assign", targets, self.exprlist())
        if e[0] not in ("call", "method"):
            raise LuaSyntaxError("syntax error: expression statement is not a call")
        return ("callstat", e)

    def funcbody(self):
        self.expect("op", "(")
        params = []
        vararg = False
        if not self.check("op", ")"):
            while True:
                if self.accept("op", "..."):
                    vararg = True
                    break
                params.append(self.expect("name")[1])
                if not self.accept("op", ","):
                    break
        self.expect("op", ")")
        b = self.block()
        self.expect("kw", "end")
        return ("function", params, vararg, b)

    def exprlist(self):
        out = [self.expr()]
        while self.accept("op", ","):
            out.append(self.expr())
        return out

    def primaryexp(self):
        if self.check("name"):
            return ("name", self.expect("name")[1])
        if self.accept("op", "("):
            e = self.expr()
            self.expect("op", ")")
            return ("paren", e)
        raise LuaSyntaxError(f"unexpected symbol {self.peek()}")

    def callargs(self):
        if self.check("string"):
            return [("string", self.expect("string")[1])]
        if self.check("op", "{"):
            return [self.table()]
        self.expect("op", "(")
        args = [] if self.check("op", ")") else self.exprlist()
        self.expect("op", ")")
        return args

    def suffixedexp(self):
        e = self.primaryexp()
        while True:
            if self.accept("op", "."):
                e = ("index", e, ("string", '"' + self.expect("name")[1] + '"'))
            elif self.accept("op", "["):
                k = self.expr()
                self.expect("op", "]")
                e = ("index", e, k)
            elif self.accept("op", ":"):
                n = self.expect("name")[1]
                e = ("method", e, n, self.callargs())
            elif self.check("op", "(") or self.check("string") or self.check("op", "{"):
                e = ("call", e, self.callargs())
            else:
                return e

    def table(self):
        self.expect("op", "{")
        items = []
        while not self.check("op", "}"):
            if self.check("op", "["):
                self.i += 1
                k = self.expr()
                self.expect("op", "]")
                self.expect("op", "=")
                items.append(("kv", k, self.expr()))
            elif self.check("name") and self.peek(1) == ("op", "="):
                k = self.expect("name")[1]
                self.expect("op", "=")
                items.append(("kv", ("string", '"' + k + '"'), self.expr()))
            else:
                items.append(("pos", self.expr()))
            if not (self.accept("op", ",") or self.accept("op", ";")):
                break
        self.expect("op", "}")
        return ("table", items)

    def simpleexp(self):
        tk = self.peek()
        if tk[0] == "number":
            self.i += 1
            return ("number", tk[1])
        if tk[0] == "string":
            self.i += 1
            return ("string", tk[1])
        if tk == ("kw", "nil"):
            self.i += 1
            return ("nil",)
        if tk == ("kw", "true") or tk == ("kw", "false"):
            self.i += 1
            return ("bool", tk[1])
        if tk == ("op", "..."):
            self.i += 1
            return ("vararg",)
        if tk == ("op", "{"):
            return self.table()
        if tk == ("kw", "function"):
            self.i += 1
            return self.funcbody()
        return self.suffixedexp()

    def expr(self, limit=0):
        tk = self.peek()
        if tk in (("kw", "not"), ("op", "-"), ("op", "#")):
            self.i += 1
            e = ("unop", tk[1], self.expr(UNARY_PRI))
        else:
            e = self.simpleexp()
        while True:
            tk = self.peek()
            op = tk[1] if tk[0] in ("op", "kw") else None
            if op not in BINPRI or BINPRI[op][0] <= limit:
                return e
            self.i += 1
            e = ("binop", op, e, self.expr(BINPRI[op][1]))


def parse(src):
    p = Parser(src)
    b = p.block()
    if not p.check("eof"):
        raise LuaSyntaxError(f"'<eof>' expected near {p.peek()}")
    return b


def parse_expr(src):
    """Parse a bare expression (visibility conditions are expressions)."""
    p = Parser(src)
    e = p.expr()
    if not p.check("eof"):
        raise LuaSyntaxError(f"'<eof>' expected near {p.peek()}")
    return e


def walk(node):
    """Yield every tuple node in an AST."""
    if isinstance(node, tuple):
        yield node
        for x in node[1:]:
            yield from walk(x)
    elif isinstance(node, list):
        for x in node:
            yield from walk(x)
