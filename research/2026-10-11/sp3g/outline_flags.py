"""Distribution of mFlags over S1 toon-outline materials (bits 20/21) in converted GLBs, with the bits the
outline pass cares about: 0x10 (cull none / double-sided at 0x6a327d), plus alpha mode, and mesh-level
_TOON_NORMAL / _SLOT6 presence. Usage: outline_flags.py <converted/s1/meshes dir>"""
import collections, glob, json, os, struct, sys
flags = collections.Counter(); alpha = collections.Counter(); ex = {}
for p in glob.glob(os.path.join(sys.argv[1], '*.glb')):
    with open(p, 'rb') as f:
        h = f.read(20); l = struct.unpack_from('<I', h, 12)[0]; j = json.loads(f.read(l))
    for mat in j.get('materials', []):
        t = mat.get('extras', {}).get('telltale', {})
        fl = t.get('mFlags', 0)
        if fl & 0x300000:
            flags[hex(fl)] += 1; alpha[t.get('mAlphaMode')] += 1; ex.setdefault(hex(fl), os.path.basename(p))
print('outline material mFlags:', dict(flags))
print('with 0x10 (double-sided):', sum(v for k, v in flags.items() if int(k, 16) & 0x10))
print('alpha modes:', dict(alpha))
print('examples:', ex)
