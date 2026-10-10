"""Whole-S1 material census over converted GLBs (JSON chunk only). Usage: s1matcensus.py <meshes dir>"""
import collections, glob, json, os, struct, sys
c = collections.Counter(); alpha = collections.Counter(); shades = collections.Counter()
files_outline = []
for p in glob.glob(os.path.join(sys.argv[1], '*.glb')):
    with open(p, 'rb') as f:
        h = f.read(20); l = struct.unpack_from('<I', h, 12)[0]; j = json.loads(f.read(l))
    attrs = set()
    for m in j.get('meshes', []):
        for pr in m['primitives']: attrs |= set(pr['attributes'])
    c['files'] += 1
    if '_TOON_NORMAL' in attrs: c['files with _TOON_NORMAL'] += 1
    if 'COLOR_0' in attrs: c['files with COLOR_0'] += 1
    for m in j.get('materials', []):
        t = m.get('extras', {}).get('telltale', {}); tx = m.get('extras', {}).get('textures', {})
        c['materials'] += 1
        alpha[t.get('mAlphaMode')] += 1
        shades[t.get('mToonShades')] += 1
        if t.get('mToonOutlineSize', 0) > 0: c['outline size > 0'] += 1
        if t.get('mToonOutlineSize', 0) > 0 and '_TOON_NORMAL' in attrs: c['outline size > 0 with toon normal'] += 1
        if t.get('mGlowIntensity', 0) > 0: c['glow > 0'] += 1
        for k in tx: c['tex:' + k] += 1
        if any(v != 0 for v in t.get('mSpecularColor', [0, 0, 0])[:3]): c['specular color != 0'] += 1
print(dict(c)); print('alphaMode', dict(alpha)); print('toonShades', dict(shades))
