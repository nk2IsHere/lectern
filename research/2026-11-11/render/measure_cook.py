"""What a cook step would make of an S2 slice, per scene: geometry pools by
vertex layout and texture arrays by (width, height, format, levels).

Usage: python3 -I measure_cook.py <slice dir> <out.json>
Reads the slice's .fscene agents' mesh lists, each mesh GLB's JSON chunk and
each texture's KTX2 header; writes the per-scene and whole-slice totals.
"""
import json
import os
import struct
import sys
from collections import Counter, defaultdict

COMP = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}
NUM = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def glb_json(path):
    with open(path, 'rb') as f:
        head = f.read(20)
        n = struct.unpack('<I', head[12:16])[0]
        return json.loads(f.read(n))


def ktx2(path):
    with open(path, 'rb') as f:
        h = f.read(48)
    fmt, _, w, hgt, _, layers, faces, levels = struct.unpack('<8I', h[12:44])
    return (w, hgt, fmt, levels), os.path.getsize(path)


def mesh_stats(path, tex_index):
    j = glb_json(path)
    acc = j['accessors']
    out = []

    def size(i):
        return acc[i]['count'] * COMP[acc[i]['componentType']] * NUM[acc[i]['type']]

    # A GLB holds the editable glTF mesh and a '<name> streams' copy of the
    # shipped packed streams; the cook reads the editable one. Batches of a
    # mesh share its vertex accessors, so bytes count each accessor once.
    # Skinned meshes have only the streams copy so far (no glTF skin).
    editable = any(not m.get('name', '').endswith(' streams') for m in j.get('meshes', []))
    for m in j.get('meshes', []):
        if editable and m.get('name', '').endswith(' streams'):
            continue
        seen = set()
        first = True
        for p in m['primitives']:
            attrs = p['attributes']
            layout = tuple(sorted(
                (k, acc[i]['componentType'], acc[i]['type']) for k, i in attrs.items()))
            verts = acc[attrs['POSITION']]['count'] if 'POSITION' in attrs else 0
            vbytes = sum(size(i) for i in attrs.values() if i not in seen)
            seen |= set(attrs.values())
            ib = p.get('indices')
            ibytes = size(ib) if ib is not None and ib not in seen else 0
            if ib is not None:
                seen.add(ib)
            skinned = 'JOINTS_0' in attrs or '_S2_BLENDINDEX_0' in attrs
            out.append((layout, verts if first else 0, vbytes, ibytes, skinned))
            first = False
    images = set()
    for img in j.get('images', []):
        uri = img.get('uri', '')
        stem = os.path.basename(uri).split('.')[0]
        if stem in tex_index:
            images.add(stem)
    return out, images


def main():
    root, out_path = sys.argv[1], sys.argv[2]
    tex_index = {}
    for dp, _, fs in os.walk(os.path.join(root, 'textures')):
        for f in fs:
            if f.endswith('.ktx2'):
                tex_index.setdefault(f[:-5], os.path.join(dp, f))
    mesh_cache = {}
    scenes = {}
    all_meshes, all_tex = set(), set()
    for name in sorted(os.listdir(os.path.join(root, 'scenes'))):
        if not name.endswith('.fscene'):
            continue
        d = json.load(open(os.path.join(root, 'scenes', name)))
        meshes = set()
        for node in d['nodes'].values():
            for c in node.get('components', []):
                if c.get('type') != 'telltale.agent':
                    continue
                for e in c['properties'].get('meshes', {}).get('list', []):
                    # Agents name meshes as '<stem>.d3dmesh'; the slice has meshes/<stem>.glb.
                    stem = e.get('s', '')
                    if stem.endswith('.d3dmesh'):
                        meshes.add(os.path.join(root, 'meshes', stem[:-8] + '.glb'))
        pools = defaultdict(lambda: [0, 0, 0, 0])  # meshes, verts, vbytes, ibytes
        skinned = [0, 0]
        textures = set()
        for mp in meshes:
            if mp not in mesh_cache:
                mesh_cache[mp] = mesh_stats(mp, tex_index) if os.path.exists(mp) else ([], set())
            prims, imgs = mesh_cache[mp]
            textures |= imgs
            for layout, verts, vb, ib, sk in prims:
                if sk:
                    skinned[0] += 1
                    skinned[1] += vb + ib
                    continue
                key = '|'.join(f'{a}:{c}:{t}' for a, c, t in layout)
                pl = pools[key]
                pl[0] += 1
                pl[1] += verts
                pl[2] += vb
                pl[3] += ib
        groups = Counter()
        tbytes = 0
        for t in textures:
            g, size = ktx2(tex_index[t])
            groups[g] += 1
            tbytes += size
        all_meshes |= meshes
        all_tex |= textures
        scenes[name] = {
            'meshes': len(meshes),
            'static_primitives': sum(p[0] for p in pools.values()),
            'layouts': len(pools),
            'pool_bytes': sum(p[2] + p[3] for p in pools.values()),
            'largest_pool': max((p[2] + p[3] for p in pools.values()), default=0),
            'skinned_primitives': skinned[0],
            'skinned_bytes': skinned[1],
            'textures': len(textures),
            'texture_groups': len(groups),
            'single_layer_groups': sum(1 for v in groups.values() if v == 1),
            'texture_bytes': tbytes,
        }
    whole = Counter()
    for t in all_tex:
        whole[ktx2(tex_index[t])[0]] += 1
    layouts = Counter()
    for mp in all_meshes:
        for layout, *_ in mesh_cache[mp][0]:
            layouts['|'.join(f'{a}:{c}:{t}' for a, c, t in layout)] += 1
    result = {
        'slice': root,
        'scenes': scenes,
        'whole': {
            'meshes': len(all_meshes),
            'textures': len(all_tex),
            'texture_groups': len(whole),
            'top_groups': [[list(k), v] for k, v in whole.most_common(12)],
            'layouts': len(layouts),
            'top_layouts': layouts.most_common(8),
        },
    }
    with open(out_path, 'w') as f:
        json.dump(result, f, indent=1)
    big = sorted(scenes.items(), key=lambda a: -a[1]['static_primitives'])[:8]
    for n, s in big:
        print(n, s)
    print('whole', {k: v for k, v in result['whole'].items() if not k.startswith('top')})


main()
