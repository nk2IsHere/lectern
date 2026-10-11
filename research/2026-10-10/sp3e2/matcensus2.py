"""Treehouse material census for SP3e2: per scene render agent, the D3DMesh triangle-set fields that
steer specular / glow / outlines / normal-env-detail maps, from the slice GLBs (extras.telltale).
Usage: matcensus2.py <slice dir> <agent_meshes.json> <out.json>"""
import json, os, struct, sys
S, AM, OUT = sys.argv[1:4]
agents = json.load(open(AM))
def glb(path):
    b = open(path, 'rb').read(); n = struct.unpack_from('<I', b, 12)[0]
    return json.loads(b[20:20 + n])
rows = []
for agent, meshes in sorted(agents.items()):
    for m in meshes:
        p = os.path.join(S, 'meshes', m.replace('.d3dmesh', '.glb'))
        if not os.path.exists(p): continue
        j = glb(p)
        attrs = set()
        for me in j.get('meshes', []):
            for pr in me['primitives']: attrs |= set(pr['attributes'])
        for i, mat in enumerate(j.get('materials', [])):
            t = (mat.get('extras') or {}).get('telltale') or {}
            tex = sorted(((mat.get('extras') or {}).get('textures') or {}).keys())
            rows.append(dict(agent=agent, mesh=m, mat=i, flags=t.get('mFlags', 0), alpha=t.get('mAlphaMode'),
                spec=t.get('mSpecularColor'), specPow=t.get('mSpecularPower'), specOnAlpha=t.get('mSpecularOnAlpha'),
                glow=t.get('mGlowIntensity'), outline=t.get('mToonOutlineSize'), outlineColor=t.get('mToonOutlineColor'),
                outlineMinZ=t.get('mToonMinZConstOutlineSize'), outlineMaxZ=t.get('mToonMaxZConstOutlineSize'),
                bump=t.get('mfBumpHeight'), refl=t.get('mfReflectivity'), tex=tex, attrs=sorted(attrs)))
json.dump(rows, open(OUT, 'w'), indent=0)
nz = lambda c: c and any(abs(x) > 1e-6 for x in c[:3])
print('materials', len(rows))
print('-- specular non-zero:')
for r in rows:
    if nz(r['spec']): print('  %-34s %-46s m%-2d flags=0x%x alpha=%s spec=%s pow=%s tex=%s' % (r['agent'], r['mesh'], r['mat'], r['flags'], r['alpha'], [round(x, 3) for x in r['spec'][:3]], r['specPow'], r['tex']))
print('-- glow > 0:'); [print('  ', r['agent'], r['mesh'], r['mat'], r['glow']) for r in rows if (r['glow'] or 0) > 0]
print('-- outline flags (0x100000 / 0x200000):')
for r in rows:
    if r['flags'] & 0x300000: print('  %-34s %-40s m%-2d flags=0x%x size=%s col=%s minZ=%s maxZ=%s attrs=%s' % (r['agent'], r['mesh'], r['mat'], r['flags'], r['outline'], r['outlineColor'][:3], r['outlineMinZ'], r['outlineMaxZ'], [a for a in r['attrs'] if a.startswith(('_', 'COLOR'))]))
print('-- normal / env / detail maps:')
for r in rows:
    if set(r['tex']) & {'normal', 'environment', 'detail', 'normalmap', 'env'}: print('  ', r['agent'], r['mesh'], r['mat'], hex(r['flags']), r['tex'], 'bump', r['bump'], 'refl', r['refl'])
