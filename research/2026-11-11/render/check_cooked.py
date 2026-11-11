"""Checks a cooked scene against its slice: for sampled meshes, each
batch's pool range (first index, count, base vertex) gives back exactly the
editable mesh's positions per index, and each array layer is its texture's
bytes. Usage: python3 -I check_cooked.py <slice> <cooked scene dir> [n]"""
import json, os, random, struct, sys

def glb(path):
    b = open(path, 'rb').read()
    n = struct.unpack('<I', b[12:16])[0]
    j = json.loads(b[20:20 + n])
    bl = struct.unpack('<I', b[20 + n:24 + n])[0] if len(b) > 20 + n else 0
    return j, b[28 + n:28 + n + bl]

def acc_rows(j, binb, i, comps):
    a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]
    size = {5126: 4, 5125: 4, 5123: 2, 5121: 1}[a['componentType']]
    fmt = {5126: 'f', 5125: 'I', 5123: 'H', 5121: 'B'}[a['componentType']]
    stride = v.get('byteStride', size * comps)
    o = v.get('byteOffset', 0) + a.get('byteOffset', 0)
    return [struct.unpack_from('<' + fmt * comps, binb, o + k * stride) for k in range(a['count'])]

slice, cooked, n = sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 25
c = json.load(open(os.path.join(cooked, 'cooked.json')))
pools = [glb(os.path.join(cooked, p['file'])) for p in c['pools']]
pos = [acc_rows(j, b, j['meshes'][0]['primitives'][0]['attributes']['POSITION'], 3) for j, b in pools]
idx = [acc_rows(j, b, j['meshes'][0]['primitives'][0]['indices'], 1) for j, b in pools]
inputs = c['inputs']
random.seed(1)
stems = random.sample(sorted(c['meshes']), min(n, len(c['meshes'])))
bad = 0
for stem in stems:
    rig = next((k for k in inputs if k.startswith('rigs/') and stem in open(os.path.join(slice, k), 'rb').read(200000).decode('latin1')), None)
    src = os.path.join(slice, rig) if rig else os.path.join(slice, 'meshes', stem + '.glb')
    j, b = glb(src)
    want = stem + '.d3dmesh' if rig else None
    mesh = next(m for m in j['meshes'] if (m['name'] == want if want else not m['name'].endswith(' streams')))
    for prim, batch in zip(mesh['primitives'], c['meshes'][stem]):
        p, first, count, base, _ = batch
        orig_pos = acc_rows(j, b, prim['attributes']['POSITION'], 3)
        orig_idx = acc_rows(j, b, prim['indices'], 1)
        got = [pos[p][base + idx[p][first + k][0]] for k in range(count)]
        exp = [orig_pos[orig_idx[k][0]] for k in range(len(orig_idx))]
        if got != exp:
            bad += 1; print('MISMATCH', stem)
for a in c['arrays'][:6]:
    arr = open(os.path.join(cooked, 'textures', a['file'] + '.ktx2'), 'rb').read()
    lvl0 = struct.unpack_from('<QQ', arr, 80)
    per = lvl0[1] // len(a['layers'])
    for i, s in enumerate(a['layers'][:3]):
        t = open(os.path.join(slice, 'textures', s + '.ktx2'), 'rb').read()
        to, tl = struct.unpack_from('<QQ', t, 80)
        if arr[lvl0[0] + i * per: lvl0[0] + (i + 1) * per] != t[to:to + tl]:
            bad += 1; print('ARRAY MISMATCH', a['file'], s)
print(f'{len(stems)} meshes, {min(6, len(c["arrays"]))} arrays checked, {bad} mismatches')
