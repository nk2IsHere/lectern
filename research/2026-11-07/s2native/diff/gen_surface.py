"""gen_surface.py <reference shader> [out.glsl]: a material's surface() from its translated
Mesh shader. Runs the shader symbolically, each register component a tree; anything fed by the
framework's lighting is opaque. The colour before fog is then light * albedo + emissive, and the
trees of albedo, emissive, alpha and glow print as GLSL. sweep.py checks what comes out."""
import re, sys

FW = ('fw',)
ZERO = ('num', 0.0)
TOK = re.compile(r'\s*(0x[0-9a-fA-F]+u?|\d+(?:\.\d*)?[eE][-+]?\d+|\d+\.\d*|\d+u?|[A-Za-z_]\w*|==|!=|<=|>=|&&|\|\||[-+*/()<>,.\[\]?:!&|^~])')
ROLE = {'BufferMaterialBase': 'MATERIAL_BASE', 'BufferMaterialMain': 'MATERIAL_MAIN', 'BufferObject': 'OBJECT'}
XYZW = 'xyzw'
# What a view-dependent surface may read, and how many of its components.
VIEW = {'TEXCOORD6': ('s.position', 3), 'TEXCOORD5': ('s.vertexNormal', 3), 'TEXCOORD3': ('s.tangent', 4)}

class Bail(Exception): pass

def tokens(s):
    out, i = [], 0
    while i < len(s):
        m = TOK.match(s, i)
        if not m:
            if s[i:].strip() == '': break
            raise Bail('token ' + s[i:i + 20])
        out.append(m[1]); i = m.end()
    return out

class P:
    def __init__(s, t): s.t, s.i = t, 0
    def peek(s): return s.t[s.i] if s.i < len(s.t) else None
    def eat(s, x=None):
        v = s.peek()
        if x is not None and v != x: raise Bail(f'want {x} got {v}')
        s.i += 1
        return v
    def expr(s):
        c = s.cmp()
        if s.peek() == '?':
            s.eat(); a = s.expr(); s.eat(':'); b = s.expr()
            return ('?', c, a, b)
        return c
    def cmp(s):
        a = s.add()
        while s.peek() in ('==', '!=', '<', '>', '<=', '>='):
            o = s.eat(); a = ('cmp', o, a, s.add())
        return a
    def add(s):
        a = s.mul()
        while s.peek() in ('+', '-'):
            o = s.eat(); a = ('bin', o, a, s.mul())
        return a
    def mul(s):
        a = s.un()
        while s.peek() in ('*', '/'):
            o = s.eat(); a = ('bin', o, a, s.un())
        return a
    def un(s):
        if s.peek() == '-':
            s.eat(); return ('neg', s.un())
        return s.post()
    def post(s):
        a = s.prim()
        while s.peek() in ('.', '['):
            if s.eat() == '.':
                a = ('sw', a, s.eat())
            else:
                i = s.expr(); s.eat(']'); a = ('ix', a, i)
        return a
    def prim(s):
        v = s.eat()
        if v == '(':
            a = s.expr(); s.eat(')'); return a
        if v is None: raise Bail('end')
        if v[0].isdigit():
            if v.startswith('0x'):
                import struct
                return ('num', struct.unpack('<f', struct.pack('<I', int(v.rstrip('u'), 16)))[0])
            return ('num', float(v.rstrip('u')))
        if s.peek() == '(':
            s.eat(); args = []
            while s.peek() != ')':
                args.append(s.expr())
                if s.peek() == ',': s.eat()
            s.eat(')')
            return ('call', v, args)
        return ('id', v)

class Run:
    def __init__(s, text, view=False):
        s.text, s.view = text, view
        s.cb = {m[2]: m[1] for m in re.finditer(r'uniform (\w+) \{[^}]*\} (cb\d+);', text)}
        s.var = {}
        for m in re.finditer(r'in vec4 psi(\d+); // (\w+)\(', text): s.var['v' + m[1]] = m[2]
        s.reg, s.depth, s.colour, s.clip, s.normal, s.gloss = {}, 0, None, [], None, None

    def get(s, name, c):
        if name[0] == 'v' and name[1:].isdigit():
            sem = s.var.get(name)
            if sem == 'TEXCOORD0':
                return ('leaf', ('s.uv0', c) if c < 2 else ('s.uv1', c - 2))
            if sem == 'COLOR0' and c == 3:
                return ('leaf', ('s.color', 3))
            if s.view and sem in VIEW and c < VIEW[sem][1]:
                return ('leaf', (VIEW[sem][0], c))
            return FW
        return s.reg.get((name, c), ('num', 0.0))

    def ev(s, n, i):
        """Component i of expression n."""
        k = n[0]
        if k == 'num': return n
        if k == 'neg':
            a = s.ev(n[1], i)
            return FW if a is FW else ('neg', a)
        if k == 'bin':
            a, b = s.ev(n[2], i), s.ev(n[3], i)
            return ('bin', n[1], a, b)
        if k == 'cmp':
            return ('cmp', n[1], s.ev(n[2], i), s.ev(n[3], i))
        if k == '?':
            return ('?', s.ev(n[1], i), s.ev(n[2], i), s.ev(n[3], i))
        if k == 'sw':
            sw = n[2]
            c = XYZW.index(sw[i if len(sw) > 1 else 0])
            b = n[1]
            if b[0] == 'id': return s.get(b[1], c)
            if b[0] == 'ix':  # cbN.data[r]
                base = b[1]
                cb = base[1][1]; row = int(b[2][1])
                role = ROLE.get(s.cb.get(cb, ''))
                if role: return ('leaf', (f'{role}({row})', c))
                if s.cb.get(cb) == 'BufferCamera' and row == 6 and c == 1: return ('leaf', ('CAMERA(6)', c))
                if s.cb.get(cb) == 'BufferScene' and row == 24: return ('leaf', ('SCENE(24)', c))
                if s.view and s.cb.get(cb) == 'BufferCamera' and row == 8: return ('leaf', ('CAMERA(8)', c))
                return FW
            if b[0] == 'call' and b[1] == 'texture': return s.tex(b, c)
            return s.ev(b, c)
        if k == 'call':
            f, a = n[1], n[2]
            if f in ('floatBitsToUint', 'uintBitsToFloat'): return s.ev(a[0], i)
            if f in ('vec2', 'vec3', 'vec4', 'uvec2', 'uvec3', 'uvec4'):
                return s.ev(a[i if len(a) > 1 else 0], 0)
            if f == 'texture': return s.tex(n, i)
            if f in ('fma', 'dxSat', 'dxMax', 'dxMin', 'floor', 'fract', 'abs', 'sqrt', 'inversesqrt', 'exp2', 'log2', 'sin', 'cos'):
                return ('f', f, [s.ev(x, i) for x in a])
            return FW
        return FW

    def tex(s, n, c):
        sampler = n[2][0]
        name = sampler[2][0][1]
        m = re.fullmatch(r'Sampler_sMaterialInput(\d+)', name)
        if not m: return FW
        uv = [s.ev(n[2][1], j) for j in (0, 1)]
        return ('tex', int(m[1]), tuple(uv), c)

    def run(s):
        t = s.text
        body = t[t.index('void shaderMain() {'):t.index('void main() {')].split('\n')[1:]
        lb = next((k for k, v in s.cb.items() if v == 'BufferLightEnv'), None)
        for line in body:
            l = line.strip()
            if l.startswith('}'):
                s.depth -= 1
            if l.endswith('{'):
                s.depth += 1
            c = re.fullmatch(r'if \((r\d+)\.([xyzw]) != 0u\) discard;', l)
            if c and s.depth == 0:
                s.clip.append(s.get(c[1], XYZW.index(c[2])))
            m = re.fullmatch(r'(\w+)\.([xyzw]+) = (.*);', l)
            if not m: continue
            d, mask, e = m[1], m[2], m[3]
            n = re.fullmatch(r'floatBitsToUint\(fma\(uintBitsToFloat\((\w+)\.([xyzw]{3})\), vec3\(2\.0, 2\.0, 2\.0\), vec3\(-1\.0, -1\.0, -1\.0\)\)\)', e)
            if n and s.normal is None:
                c = [s.get(n[1], XYZW.index(ch)) for ch in n[2]]
                if all(x[0] == 'tex' for x in c): s.normal = c
            q = re.search(r'fma\(uintBitsToFloat\((\w+)\.([xyzw])+\), vec3\(1\.0416666, 0\.475, 0\.018229166\)', e)
            if q and s.gloss is None: s.gloss = s.get(q[1], XYZW.index(q[2]))
            fog = f'(-uintBitsToFloat({lb}.data[5].xyz))'
            if s.colour is None and lb and fog in e:
                # Fog's first step is often fused into the combine; with it
                # zeroed the statement is the colour before fog.
                t = P(tokens(e.replace(fog, 'vec3(0.0, 0.0, 0.0)'))).expr()
                s.colour = [s.ev(t, c) for c in range(3)]
            try:
                tree = P(tokens(e)).expr()
                vals = [s.ev(tree, i) for i in range(len(mask))]
            except (Bail, IndexError, ValueError, TypeError):
                vals = [FW] * len(mask)
            for i, ch in enumerate(mask):
                s.reg[(d, XYZW.index(ch))] = FW if s.depth > 0 else vals[i]
        return s

_memo = {}
def fw(n):
    k = id(n)
    if k in _memo: return _memo[k][0]
    t = n[0]
    if t == 'fw': r = True
    elif t in ('num', 'leaf'): r = False
    elif t == 'neg': r = fw(n[1])
    elif t in ('bin', 'cmp'): r = fw(n[2]) or fw(n[3])
    elif t == '?': r = fw(n[1]) or fw(n[2]) or fw(n[3])
    elif t == 'f': r = any(fw(x) for x in n[2])
    elif t == 'tex': r = False  # a framework UV is the sphere map's
    _memo[k] = (r, n)
    return r

def split(n):
    """light * albedo + emissive: (albedo, emissive or None)."""
    if n[0] == 'f' and n[1] == 'fma':
        a, b, c = n[2]
        c = None if c == ZERO else c
        if not fw(a) and not fw(b) and c is not None and fw(c):
            # An emissive term wrapped around the lit colour.
            al, e = split(c)
            m = ('bin', '*', a, b)
            return al, m if e is None else ('bin', '+', e, m)
        if fw(a) and not fw(b): return b, c
        if fw(b) and not fw(a): return a, c
        raise Bail('fma shape')
    if n[0] == 'bin' and n[1] == '*':
        if fw(n[2]) and not fw(n[3]): return n[3], None
        if fw(n[3]) and not fw(n[2]): return n[2], None
    if n[0] == 'bin' and n[1] == '+':
        if n[3] == ZERO: return split(n[2])
        if not fw(n[3]):
            a, e = split(n[2])
            return a, n[3] if e is None else ('bin', '+', e, n[3])
        if not fw(n[2]):
            a, e = split(n[3])
            return a, n[2] if e is None else ('bin', '+', e, n[2])
    raise Bail('colour shape ' + n[0])

def without_fog(n):
    """The colour with the zero that stood in for fog's first step taken out."""
    if n[0] == 'bin' and n[1] == '+' and n[3] == ZERO: return n[2]
    if n[0] == 'f' and n[1] == 'fma' and n[2][2] == ZERO: return ('bin', '*', n[2][0], n[2][1])
    return n

def factors(n):
    if n[0] == 'bin' and n[1] == '*': return factors(n[2]) + factors(n[3])
    return [n]

def specular(n):
    """A sum of baked specular light times the material's colour, and emissive: (colour, emissive)."""
    if n[0] == 'bin' and n[1] == '+':
        a, b = (n[3], n[2]) if fw(n[2]) else (n[2], n[3])
        if not fw(a): return specular(b)[0], a
    f = factors(n)
    if sum(fw(x) for x in f) != 1: raise Bail('specular shape')
    rest = [x for x in f if not fw(x)]
    k = 1.0
    for x in [x for x in rest if x[0] == 'num']: k *= x[1]
    rest = [x for x in rest if x[0] != 'num']
    if not rest: return ('num', k), None
    c = rest[0]
    for x in rest[1:]: c = ('bin', '*', c, x)
    return ('bin', '*', c, ('num', k)), None

def untint(n):
    def tint(x): return x[0] == 'leaf' and x[1][0] == 'OBJECT(8)'
    if n[0] == 'bin' and n[1] == '*':
        if tint(n[3]): return n[2]
        if tint(n[2]): return n[3]
    raise Bail('no object tint')

def vec(ns, used):
    """A vec3 value: identical components print as one scalar."""
    t = text(ns, used)
    return f'vec3({t})' if all(x == ns[0] for x in ns) else t

def text(ns, used):
    """One GLSL expression for parallel component trees."""
    n = ns[0]
    same = all(x[0] == n[0] for x in ns)
    if same and n[0] == 'num':
        v = {x[1] for x in ns}
        if len(v) == 1: return repr(float(n[1]))
        return f'vec{len(ns)}({", ".join(repr(float(x[1])) for x in ns)})'
    if same and n[0] == 'leaf' and all(x[1][0] == n[1][0] for x in ns):
        chars = ''.join(XYZW[x[1][1]] for x in ns)
        return f'{n[1][0]}.{chars[0] if len(set(chars)) == 1 else chars}'
    if same and n[0] == 'tex' and all(x[1] == n[1] and x[2] == n[2] for x in ns):
        chars = ''.join(XYZW[x[3]] for x in ns)
        return f'{tex_head(n, used)}.{chars[0] if len(set(chars)) == 1 else chars}'
    if same and n[0] == 'neg': return f'-({text([x[1] for x in ns], used)})'
    if same and n[0] == 'bin' and all(x[1] == n[1] for x in ns):
        return f'({text([x[2] for x in ns], used)} {n[1]} {text([x[3] for x in ns], used)})'
    if same and n[0] == 'f' and all(x[1] == n[1] for x in ns):
        a = [text([x[2][j] for x in ns], used) for j in range(len(n[2]))]
        if n[1] == 'fma': return f'({a[0]} * {a[1]} + {a[2]})'
        if n[1] == 'dxSat': return f'clamp({a[0]}, 0.0, 1.0)'
        name = {'dxMax': 'max', 'dxMin': 'min'}.get(n[1], n[1])
        return f'{name}({", ".join(a)})'
    if same and n[0] == '?':
        raise Bail('vector select') if len(ns) > 1 else None
    if len(ns) > 1:
        return f'vec{len(ns)}({", ".join(text([x], used) for x in ns)})'
    if n[0] == '?':
        return f'({text([n[1]], used)} ? {text([n[2]], used)} : {text([n[3]], used)})'
    if n[0] == 'cmp':
        return f'({text([n[2]], used)} {n[1]} {text([n[3]], used)})'
    raise Bail('print ' + n[0])

def sphere(c):
    """The sphere map's UV is a framework direction scaled into 0 to 1."""
    half = ('num', 0.5)
    return c[0] == 'f' and c[1] == 'fma' and fw(c[2][0]) and c[2][1] == half and c[2][2] == half

def tex_head(n, used):
    uv = n[2]
    if all(sphere(c) for c in uv):
        used.add('sphere'); return f'TEX({n[1]}), s.sphere)'
    if uv[0] == ('leaf', ('s.uv0', 0)) and uv[1] == ('leaf', ('s.uv0', 1)): return f'TEX({n[1]}), s.uv0)'
    if uv[0] == ('leaf', ('s.uv1', 0)) and uv[1] == ('leaf', ('s.uv1', 1)): return f'TEX({n[1]}), s.uv1)'
    if any(fw(c) for c in uv): raise Bail('uv mixes the framework')
    return f'TEX({n[1]}), vec2({text([uv[0]], used)}, {text([uv[1]], used)}))'

def generate(t):
    # Most surfaces read textures and constants; a view-dependent one is retried
    # with the view's inputs as its own.
    try:
        return _generate(t, False)
    except Bail:
        _memo.clear()
        return _generate(t, True)

def normalises(r):
    v = next((k for k, x in r.var.items() if x == 'TEXCOORD5'), None)
    return v is not None and f'uintBitsToFloat({v}.z), uintBitsToFloat({v}.z)' in r.text

def _generate(t, view):
    r = Run(t, view).run()
    # The effect needs the pixel's position, for fog at the least.
    if 'TEXCOORD6' not in r.var.values(): raise Bail('no position')
    if r.colour is None: raise Bail('no fog anchor')
    used, lines = set(), []
    for c in r.clip:
        if c[0] != '?' or fw(c[1]): raise Bail('clip shape')
        lines.append(f'  if {text([c[1]], used)} discard;')
    unlit = not any(fw(c) for c in r.colour)
    if unlit:
        lines.append(f'  o.emissive = {vec([without_fog(c) for c in r.colour], used)};')
    else:
        albedo, emissive, spec = [], [], []
        for c in r.colour:
            a, e = split(c); albedo.append(untint(a))
            sp = None
            if e is not None and fw(e): sp, e = specular(e)
            emissive.append(e); spec.append(sp)
        if any(fw(x) for x in albedo): raise Bail('albedo needs the framework')
        lines.append(f'  o.albedo = {vec(albedo, used)};')
        if any(e is not None for e in emissive):
            if not all(e is not None for e in emissive): raise Bail('partial emissive')
            lines.append(f'  o.emissive = {vec(emissive, used)};')
        if any(x is not None for x in spec):
            if not all(x is not None for x in spec): raise Bail('partial specular')
            if r.gloss is None: raise Bail('no gloss')
            lines.append(f'  o.specular = {vec(spec, used)};')
            lines.append(f'  o.gloss = {text([r.gloss], used)};')
    alpha = r.reg.get(('o0', 3), ('num', 1.0))
    if fw(alpha): raise Bail('alpha needs the framework')
    if alpha != ('num', 1.0): lines.append(f'  o.alpha = {text([alpha], used)};')
    glow = r.reg.get(('o1', 0))
    if glow is not None and glow != ZERO:
        cam = ('leaf', ('CAMERA(6)', 1))
        if not (glow[0] == 'bin' and glow[1] == '*' and cam in (glow[2], glow[3])): raise Bail('glow shape')
        g = glow[3] if glow[2] == cam else glow[2]
        if fw(g): raise Bail('glow needs the framework')
        lines.append(f'  o.glow = {text([g], used)};')
    head = '#define SURFACE_REFLECTS\n' if 'sphere' in used or normalises(r) else ''
    if unlit: head += '#define SURFACE_UNLIT\n'
    if any(l.startswith('  o.specular') for l in lines): head = '#define SURFACE_SPECULAR\n' + head
    if r.normal:
        head += '#define SURFACE_NORMAL\nvec3 surfaceNormal(SurfaceIn s) {\n  return ' + text(r.normal, used) + ' * 2.0 - 1.0;\n}\n'
    return head + '// Generated by gen_surface.py.\nvoid surface(SurfaceIn s, inout SurfaceOut o) {\n' + '\n'.join(lines) + '\n}\n'

if __name__ == '__main__':
    src = generate(open(sys.argv[1]).read().split('\n', 1)[1])
    if len(sys.argv) > 2: open(sys.argv[2], 'w').write(src)
    else: print(src)
