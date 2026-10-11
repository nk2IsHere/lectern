"""Per-mesh toon-outline material fields from converted S1 GLBs (JSON chunk only): mFlags bits 20/21,
mToonOutlineSize, Min/MaxZ, colour, and whether the primitive carries _TOON_NORMAL / _SLOT6 (COLOR1).
Also prints the predicted SceneToonOutline2 band width in pixels at 1080p for depth-clamp 2 and 5,
px = 0.025*size*C1x*H / (2*0.606693*dc) with C1x = 1 (see REPORT-outline.txt section 2).
Usage: outline_mats.py <glb> ...  (or a glob of meshes)"""
import json, os, struct, sys
for p in sys.argv[1:]:
    with open(p, 'rb') as f:
        h = f.read(20); l = struct.unpack_from('<I', h, 12)[0]; j = json.loads(f.read(l))
    attrs = set()
    for m in j.get('meshes', []):
        for pr in m['primitives']: attrs |= set(pr['attributes'])
    for mat in j.get('materials', []):
        t = mat.get('extras', {}).get('telltale', {})
        fl = t.get('mFlags', 0)
        if not fl & 0x300000: continue
        s = t.get('mToonOutlineSize', 0)
        px = lambda dc: 0.025 * s * 1080 / (2 * 0.606693 * dc)
        print('%-40s %-28s flags=0x%07x size=%.3g minZ=%g maxZ=%g col=%s toonN=%s slot6=%s  px@1080(dc=2..5)=%.2f..%.2f' % (
            os.path.basename(p), mat.get('name', '')[:28], fl, s, t.get('mToonMinZConstOutlineSize'),
            t.get('mToonMaxZConstOutlineSize'), [round(x, 3) for x in t.get('mToonOutlineColor', [])],
            '_TOON_NORMAL' in attrs, '_SLOT6' in attrs, px(2), px(5)))
