"""Whole-S1 toon-outline census over converted GLBs (JSON chunk only).
Per material: mFlags bits 20 (0x100000 eFlagNewToonOutline -> effect 11) and 21 (0x200000
eFlagHasToonOutline -> outline draw submitted), size/minZ/maxZ, colours; per mesh: _TOON_NORMAL
(slot 8 = NORMAL1) and _SLOT6 (slot 6 = COLOR1, the width multiplier SceneToonOutline2 reads).
Usage: outline_census.py <converted/s1/meshes dir> [--list]"""
import collections, glob, json, os, struct, sys
c = collections.Counter(); sizes = collections.Counter(); names = collections.defaultdict(list)
slot6 = []
for p in sorted(glob.glob(os.path.join(sys.argv[1], '*.glb'))):
    with open(p, 'rb') as f:
        h = f.read(20); l = struct.unpack_from('<I', h, 12)[0]; j = json.loads(f.read(l))
    attrs = set()
    for m in j.get('meshes', []):
        for pr in m['primitives']: attrs |= set(pr['attributes'])
    n = os.path.basename(p)[:-4]
    c['meshes'] += 1
    if '_TOON_NORMAL' in attrs: c['meshes with _TOON_NORMAL (slot 8)'] += 1
    if '_SLOT6' in attrs: c['meshes with _SLOT6 (slot 6 COLOR1)'] += 1; slot6.append(n)
    for mat in j.get('materials', []):
        t = mat.get('extras', {}).get('telltale', {})
        fl = t.get('mFlags', 0)
        c['materials'] += 1
        b20, b21 = bool(fl & 0x100000), bool(fl & 0x200000)
        if b20 or b21:
            key = 'bit20=%d bit21=%d' % (b20, b21)
            c['materials ' + key] += 1
            sizes[(round(t.get('mToonOutlineSize', 0), 3), t.get('mToonMinZConstOutlineSize'), t.get('mToonMaxZConstOutlineSize'),
                   tuple(round(x, 3) for x in t.get('mToonOutlineColor', [])), tuple(round(x, 3) for x in t.get('mToonOutlineInvertColor', [])), key)] += 1
            names[key].append(n)
            if '_SLOT6' in attrs: c['outline materials on a mesh with _SLOT6'] += 1
            if '_TOON_NORMAL' not in attrs: c['outline materials WITHOUT _TOON_NORMAL'] += 1
for k, v in sorted(c.items()): print('%-55s %d' % (k, v))
print('meshes with _SLOT6:', slot6)
print('(size, minZ, maxZ, colour, invert colour, bits) -> materials')
for k, v in sorted(sizes.items(), key=lambda kv: -kv[1]): print('  ', k, v)
if '--list' in sys.argv:
    for k, v in names.items(): print(k, sorted(set(v)))
else:
    for k, v in names.items():
        s = sorted(set(x.split('_')[0] + '_' + x.split('_')[1] if '_' in x else x for x in v))
        print(k, len(set(v)), 'meshes; prefixes:', s[:60])
