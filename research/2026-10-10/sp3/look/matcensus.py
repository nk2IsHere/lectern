"""Census of S1 GLB materials (extras.telltale = TriangleSet material, extras.textures) in a slice.
Usage: matcensus.py <slice dir> <out.json>"""
import collections, glob, json, os, struct, sys

def glb_json(p):
    b = open(p, 'rb').read()
    l = struct.unpack_from('<I', b, 12)[0]
    return json.loads(b[20:20 + l])

sl, out = sys.argv[1], sys.argv[2]
C = collections.Counter
stats = collections.defaultdict(C)
rows = []
for kind in ('meshes', 'rigs'):
    for p in sorted(glob.glob(os.path.join(sl, kind, '*.glb'))):
        j = glb_json(p)
        mesh_attrs = set()
        for m in j.get('meshes', []):
            for pr in m['primitives']:
                mesh_attrs |= set(pr['attributes'])
        for mi, m in enumerate(j.get('materials', [])):
            t = m.get('extras', {}).get('telltale', {})
            tx = m.get('extras', {}).get('textures', {})
            f = t.get('mFlags', 0)
            stats[kind]['materials'] += 1
            stats['alphaMode'][t.get('mAlphaMode')] += 1
            stats['flags'][hex(f)] += 1
            for k in tx: stats['texslot'][k] += 1
            stats['toonShades'][t.get('mToonShades')] += 1
            stats['toonOutlineSize'][t.get('mToonOutlineSize')] += 1
            stats['toonOutlineColor'][str(t.get('mToonOutlineColor'))] += 1
            stats['glow'][t.get('mGlowIntensity')] += 1
            stats['ambientColor'][str(t.get('mAmbientColor'))] += 1
            stats['specularColor'][str(t.get('mSpecularColor'))] += 1
            stats['diffuseColor'][str(t.get('mDiffuseColor'))] += 1
            stats['receiveShadow'][t.get('mReceiveShadowIntensity')] += 1
            stats['uvgen'][t.get('mUVGenMode')] += 1
            stats['doubleSided'][m.get('doubleSided')] += 1
            stats['hasBase'][('baseColorTexture' in m.get('pbrMetallicRoughness', {}))] += 1
            for a in mesh_attrs:
                if a not in ('POSITION', 'NORMAL', 'TEXCOORD_0', 'JOINTS_0', 'WEIGHTS_0'): stats['attrs(' + kind + ')'][a] += 1
            rows.append({'file': os.path.relpath(p, sl), 'mat': mi, 'flags': f, 'alpha': t.get('mAlphaMode'),
                         'tex': sorted(tx), 'toonShades': t.get('mToonShades'), 'outline': t.get('mToonOutlineSize'),
                         'outlineColor': t.get('mToonOutlineColor'), 'glow': t.get('mGlowIntensity'),
                         'attrs': sorted(mesh_attrs)})
json.dump({'stats': {k: {str(a): b for a, b in v.items()} for k, v in stats.items()}, 'rows': rows}, open(out, 'w'), indent=0)
for k, v in stats.items():
    print(k, dict(v.most_common(25)))
