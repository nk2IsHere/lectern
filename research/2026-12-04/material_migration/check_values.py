"""Checks the values functions of a folder of glTF materials against their glTF fields.

Run as `python3 check_values.py <folder>`, where the folder holds `meshes/`, `materials/` and `surfaces/` as the
slicer or `write_overlay.dart` writes them. For every standard material with `MCSM_material.values`, the script
runs the function's GLSL on the material's `parameters` and compares each field it sets with the glTF field that
holds the result of the material's own values. It prints the counts and the first mismatches.
"""

import json
import os
import re
import struct
import sys


class V:
    """A GLSL vector or scalar of floats."""

    def __init__(self, *c):
        self.c = [float(x) for x in c]

    def __getattr__(self, name):
        if name and all(ch in 'xyzw' for ch in name):
            out = [self.c[0 if len(self.c) == 1 else 'xyzw'.index(ch)] for ch in name]
            return V(*out)
        raise AttributeError(name)

    def _op(self, o, f):
        o = o if isinstance(o, V) else V(o)
        n = max(len(self.c), len(o.c))
        a = self.c * n if len(self.c) == 1 else self.c
        b = o.c * n if len(o.c) == 1 else o.c
        return V(*[f(x, y) for x, y in zip(a, b)])

    __add__ = lambda s, o: s._op(o, lambda x, y: x + y)
    __radd__ = lambda s, o: V(o)._op(s, lambda x, y: x + y)
    __sub__ = lambda s, o: s._op(o, lambda x, y: x - y)
    __rsub__ = lambda s, o: V(o)._op(s, lambda x, y: x - y)
    __mul__ = lambda s, o: s._op(o, lambda x, y: x * y)
    __rmul__ = lambda s, o: V(o)._op(s, lambda x, y: x * y)
    __truediv__ = lambda s, o: s._op(o, lambda x, y: x / y if y else float('inf'))
    __neg__ = lambda s: V(*[-x for x in s.c])
    __gt__ = lambda s, o: s.c[0] > (o.c[0] if isinstance(o, V) else o)
    __ge__ = lambda s, o: s.c[0] >= (o.c[0] if isinstance(o, V) else o)
    __lt__ = lambda s, o: s.c[0] < (o.c[0] if isinstance(o, V) else o)
    __le__ = lambda s, o: s.c[0] <= (o.c[0] if isinstance(o, V) else o)


def vec(*args):
    c = []
    for a in args:
        c.extend(a.c if isinstance(a, V) else [float(a)])
    return V(*c)


def clamp(x, lo, hi):
    x = x if isinstance(x, V) else V(x)
    return V(*[min(max(v, float(lo if not isinstance(lo, V) else lo.c[0])),
                   float(hi if not isinstance(hi, V) else hi.c[0])) for v in x.c])


def py(expr):
    expr = re.sub(r'\bvec[234]\(', 'vec(', expr)
    m = re.match(r'^(.*?) \? (.*) : (.*)$', expr)
    if m:
        expr = '((%s) if (%s) else (%s))' % (m[2], m[1], m[3])
    return expr


def glb_json(path):
    b = open(path, 'rb').read()
    n = struct.unpack('<I', b[12:16])[0]
    return json.loads(b[20:20 + n])


def fields_of(mat, own):
    pbr = mat.get('pbrMetallicRoughness', {})
    exact = own.get('exact', {})
    base = exact.get('baseColorFactor', pbr.get('baseColorFactor', [1, 1, 1, 1]))
    emissive = exact.get('emissiveFactor', mat.get('emissiveFactor'))
    if 'emissiveFactor' not in exact and emissive is not None:
        s = mat.get('extensions', {}).get('KHR_materials_emissive_strength', {}).get('emissiveStrength', 1)
        emissive = [x * s for x in emissive]
    spec = mat.get('extensions', {}).get('KHR_materials_specular', {})
    return {
        'baseColorFactor': base[:3],
        'opacity': [base[3]],
        'alphaCutoff': [exact.get('alphaCutoff', own.get('alphaCutoff', mat.get('alphaCutoff')))],
        'normalScale': [mat.get('normalTexture', {}).get('scale')],
        'specularFactor': exact.get('specularColorFactor', spec.get('specularColorFactor')),
        'gloss': [own.get('gloss')],
        'emissiveFactor': emissive,
        'environmentFactor': [own.get('environment', {}).get('intensity')],
        'glow': [own.get('glow', {}).get('factor')],
    }


def run(text, params):
    env = {'vec': vec, 'clamp': clamp, 'Object': type('O', (), {'sObjectMaterialTime': V(0)})}
    for k, v in params.items():
        env[k] = V(*v) if isinstance(v, list) else V(v)
    out = {}
    for line in text.splitlines():
        m = re.match(r'^  (?:vec4 )?(\w+) = (.*);$', line)
        if not m:
            continue
        env[m[1]] = eval(py(m[2]), env)
        out[m[1]] = env[m[1]]
    return out


def main(folder):
    files = []
    for sub in ('meshes', 'materials'):
        d = os.path.join(folder, sub)
        if os.path.isdir(d):
            files += [os.path.join(d, f) for f in sorted(os.listdir(d))]
    n = bad = 0
    shown = 0
    for f in files:
        j = glb_json(f) if f.endswith('.glb') else json.load(open(f))
        for mat in j.get('materials', []):
            own = mat.get('extensions', {}).get('MCSM_material')
            if not own or 'values' not in own:
                continue
            fn = own['values']['function']
            path, func = fn.split('#')
            h = func[len('values_'):]
            text = open(os.path.join(folder, path)).read()
            got = run(text, own.get('parameters', {}))
            want = fields_of(mat, own)
            n += 1
            for field in own['values']['fields']:
                g = got['%s_%s' % (field, h)].c
                w = want[field]
                ok = w is not None and len(g) == len(w) and all(
                    x is not None and abs(a - x) <= 1e-6 * max(1, abs(x)) for a, x in zip(g, w))
                if not ok:
                    bad += 1
                    if shown < 10:
                        shown += 1
                        print('%s %s %s: function %s, glTF %s' % (f, mat.get('name'), field, g, w))
    print('%d materials with a values function, %d fields that differ' % (n, bad))


if __name__ == '__main__':
    main(sys.argv[1])
