"""S2a slice check: renders a slice's scene meshes from an oracle camera, so a
slice can be put beside the exe's frame before S2's look exists.

Agents are placed by the oracle state's world transforms (harness `h state`);
each rigid agent draws its manifest meshes (GLBs from the slice, with their
visibility), characters draw their rig in its bind pose (no clips), and the
camera is the state's camera agent: it looks along its local +Z with +Y up,
and its vertical angle is `Field of View` x scale x 0.75 degrees
(formats/telltale/visual/frame.md). The colour is the base-colour texture,
times the scene's lightmap where a mesh has one: the agent's
`Render Scene Lightmap Data` entry for light quality 0 picks the page of
`T3LightSceneInternalData`, slice 0 of the atlas, through UV set 5 x scale +
offset (formats/telltale/visual/textures.md "Lightmap atlases"). The lightmap
decode is S2d's; this uses ambient + k x rgb, enough to see placement.

python3 -I render_view.py <slice> <state.json> <out.png> --fov=<deg>
    [--fovscale=1] [--size=1280x720] [--only=<substr,...>] [--skip=<substr,...>]
    [--hide-mesh=<substr,...>] [--probe=x,y;...] [--list-blended] [--mode=albedo|lit|lightmap[-bgr]] (-bgr: the atlas read blue-first) [--characters]
"""
import json
import math
import os
import struct
import subprocess
import sys

import numpy as np

COMP = {5126: ('<f4', 4), 5123: ('<u2', 2), 5121: ('u1', 1), 5125: ('<u4', 4)}
NCOMP = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def load_glb(path):
    b = open(path, 'rb').read()
    n = struct.unpack_from('<I', b, 12)[0]
    j = json.loads(b[20:20 + n])
    if len(b) <= 20 + n:
        return j, b''
    m = struct.unpack_from('<I', b, 20 + n)[0]
    return j, b[28 + n:28 + n + m]


def accessor(j, binb, i):
    a = j['accessors'][i]
    v = j['bufferViews'][a['bufferView']]
    dt, size = COMP[a['componentType']]
    k = NCOMP[a['type']]
    off = v.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = v.get('byteStride', size * k)
    raw = np.frombuffer(binb, np.uint8, count=stride * (a['count'] - 1) + size * k, offset=off)
    rows = np.lib.stride_tricks.as_strided(raw, (a['count'], size * k), (stride, 1))
    out = np.ascontiguousarray(rows).view(dt).reshape(a['count'], k).astype(np.float64)
    if a.get('normalized'):
        out /= {1: 255.0, 2: 65535.0}[size]
    return out


def quat_mat3(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def trs(t, q, s=(1, 1, 1)):
    m = np.eye(4)
    m[:3, :3] = quat_mat3(q) @ np.diag(s)
    m[:3, 3] = t
    return m


def node_worlds(j):
    parents = {c: i for i, n in enumerate(j['nodes']) for c in n.get('children', [])}
    out = {}

    def w(i):
        if i not in out:
            n = j['nodes'][i]
            if 'matrix' in n:
                m = np.array(n['matrix']).reshape(4, 4).T
            else:
                m = trs(n.get('translation', [0, 0, 0]), n.get('rotation', [0, 0, 0, 1]), n.get('scale', [1, 1, 1]))
            out[i] = w(parents[i]) @ m if i in parents else m
        return out[i]

    for i in range(len(j['nodes'])):
        w(i)
    return out


_images = {}


def image(path):
    if path not in _images:
        if not os.path.exists(path):
            _images[path] = None
        else:
            raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-f', 'rawvideo', '-pix_fmt', 'rgba', '-'],
                                 check=True, capture_output=True).stdout
            info = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                                   'stream=width,height', '-of', 'csv=p=0', path], check=True,
                                  capture_output=True).stdout.decode().strip().split(',')
            w, h = int(info[0]), int(info[1])
            _images[path] = np.frombuffer(raw, np.uint8).reshape(h, w, 4).astype(np.float32) / 255
    return _images[path]


def sample(img, uv):
    h, w, _ = img.shape
    x = np.mod(np.floor(uv[:, 0] * w).astype(int), w)
    y = np.mod(np.floor(uv[:, 1] * h).astype(int), h)
    return img[y, x]


def bilinear(img, uv):
    # The atlases are sampled filtered (sampler state 0x100: clamp, linear).
    h, w, _ = img.shape
    x = np.clip(uv[:, 0] * w - 0.5, 0, w - 1)
    y = np.clip(uv[:, 1] * h - 0.5, 0, h - 1)
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    x1, y1 = np.minimum(x0 + 1, w - 1), np.minimum(y0 + 1, h - 1)
    fx, fy = (x - x0)[:, None], (y - y0)[:, None]
    top = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    bot = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return top * (1 - fy) + bot * fy


def find_type(v, t):
    if isinstance(v, dict):
        if v.get('$type') == t:
            return v
        for x in v.values():
            r = find_type(x, t)
            if r is not None:
                return r
    elif isinstance(v, list):
        for x in v:
            r = find_type(x, t)
            if r is not None:
                return r
    return None


def main():
    root, state_path, outp = sys.argv[1:4]
    args = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1') for a in sys.argv[4:])
    W, H = map(int, args.get('size', '1280x720').split('x'))
    only = [s for s in args.get('only', '').split(',') if s]
    skip = [s for s in args.get('skip', '').split(',') if s]
    hide_mesh = [s for s in args.get('hide-mesh', '').split(',') if s]
    mode = args.get('mode', 'lit')
    m = json.load(open(os.path.join(root, 'manifest.json')))
    st = json.load(open(state_path))
    where = {a['name']: a for a in st['agents']}
    cam = where[st['camera']]
    # The scene's atlas pages for light quality 0.
    pages = []
    for a in m['agents']:
        if a['kind'] == 'scene':
            lsd = find_type(a['keys'], 'T3LightSceneInternalData')
            if lsd:
                for p in lsd['mEntryForQuality[0]']['mLightmapPages']:
                    f = p['mhTextureAtlas'].get('file', '')
                    pages.append(os.path.join(root, 'textures', f.rsplit('.', 1)[0] + '.png'))
    C = np.array(cam['position'])
    R = quat_mat3(cam['rotation'])
    fovy = math.radians(float(args['fov']) * float(args.get('fovscale', 1)) * 0.75)
    f = (H / 2) / math.tan(fovy / 2)
    color = np.zeros((H, W, 3), np.float32)
    color[:] = 0.05
    depth = np.full((H, W), np.inf)
    owner = np.full((H, W), -1)
    prims = []
    queued = []  # (alphaMode, mean depth, raster arguments)
    drawn = 0
    for a in m['agents']:
        name = a['name']
        if only and not any(s in name for s in only):
            continue
        if any(s in name for s in skip) or name not in where or where[name].get('hidden'):
            continue
        out = a.get('outputs', {})
        if 'rig' in out:
            if 'characters' not in args:
                continue
            glbs = [(out['rig'], None)]
        else:
            vis = {x['mesh'].rsplit('.', 1)[0]: x['visible'] for x in a['meshes']}
            glbs = [(g, vis.get(os.path.basename(g)[:-4], True)) for g in out.get('meshes', [])]
        # The state has no scale: the scene's own Render Global/Axis Scale.
        g = a['keys'].get('Render Global Scale', 1.0)
        ax = a['keys'].get('Render Axis Scale', [1.0, 1.0, 1.0])
        A = trs(where[name]['position'], where[name]['rotation'], [g * x for x in ax])
        entries = (a['keys'].get('Render Scene Lightmap Data') or {}).get('mEntries', [])
        for rel, visible in glbs:
            if visible is False:
                continue
            path = os.path.join(root, rel)
            if not os.path.exists(path):
                continue
            j, binb = load_glb(path)
            if not binb:
                continue
            nw = node_worlds(j)
            stem = os.path.basename(rel)[:-4]
            lm_entry = next((e for e in entries if e['mLightQuality'] == 0 and
                             e['mMeshName'].get('name', '').rsplit('.', 1)[0] == stem), None)
            for ni, n in enumerate(j['nodes']):
                if 'mesh' not in n or any(s in n.get('name', '') for s in hide_mesh):
                    continue
                if 'rig' in out and j['nodes'][ni].get('extras', {}).get('visible') is False:
                    continue
                mesh = j['meshes'][n['mesh']]
                # extras.uvSets: UV set name -> TEXCOORD index; set 5 is the lightmap's.
                lm_slot = mesh.get('extras', {}).get('uvSets', {}).get('uv5')
                M = A @ nw[ni]
                for p in mesh['primitives']:
                    at = p['attributes']
                    pos = accessor(j, binb, at['POSITION'])
                    wp = pos @ M[:3, :3].T + M[:3, 3]
                    v = (wp - C) @ R  # camera space: x left, y up, z forward
                    idx = accessor(j, binb, p['indices']).astype(int).reshape(-1, 3)
                    uv0 = accessor(j, binb, at['TEXCOORD_0']) if 'TEXCOORD_0' in at else np.zeros((len(pos), 2))
                    uvl = accessor(j, binb, at[f'TEXCOORD_{lm_slot}']) \
                        if lm_slot is not None and f'TEXCOORD_{lm_slot}' in at else None
                    mat = j['materials'][p['material']] if 'material' in p else {}
                    tex = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
                    img = None
                    gray = False
                    if tex is not None:
                        uri = j['images'][j['textures'][tex['index']]['source']]['uri']
                        tpath = os.path.normpath(os.path.join(os.path.dirname(path), uri))
                        img = image(tpath)
                        side = tpath[:-4] + '.json'
                        gray = os.path.exists(side) and json.load(open(side)).get('colorMode') == 2
                    lm = None
                    if mode.startswith(('lit', 'lightmap')) and lm_entry is not None and uvl is not None and lm_entry['mTexturePage'] < len(pages):
                        lm = image(pages[lm_entry['mTexturePage']])
                    # Vertex alpha (COLOR_0.a) scales a blended material's alpha.
                    va = accessor(j, binb, at['COLOR_0'])[:, 3] if 'COLOR_0' in at else np.ones(len(pos))
                    am = mat.get('alphaMode', 'OPAQUE')
                    prims.append(f"{name} {rel} node {n.get('name')} material "
                                 f"{mat.get('name')} texture {img is not None} "
                                 f"{am}{'-GRAY' if gray and am == 'BLEND' else ''}")
                    if am == 'BLEND' and gray:
                        am = 'BLEND-GRAY'
                    queued.append((am, float(v[:, 2].mean()),
                                   (v, idx, uv0, uvl, img, lm, lm_entry, va, am, len(prims) - 1)))
    # Opaque and alpha-tested first; blended ones after, far to near, tested
    # against the depth but not writing it (formats/telltale/visual/materials.md).
    queued.sort(key=lambda q: (q[0].startswith('BLEND'), -q[1] if q[0].startswith('BLEND') else 0))
    for _, _, a in queued:
        v, idx, uv0, uvl, img, lm, lm_entry, va, am, pid = a
        raster(color, depth, v, idx, uv0, uvl, img, lm, lm_entry, f, W, H, mode, owner, pid, va, am)
        drawn += 1
    out = (np.clip(color, 0, 1) * 255).astype(np.uint8)
    out = np.concatenate([out, np.full((H, W, 1), 255, np.uint8)], 2)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', f'{W}x{H}',
                    '-i', '-', outp], input=out.tobytes(), check=True)
    print(f'{drawn} primitives drawn')
    # --list-blended: the non-opaque primitives that own pixels, with pixel counts.
    if 'list-blended' in args:
        ids, counts = np.unique(owner[owner >= 0], return_counts=True)
        for i, c in zip(ids, counts):
            if not prims[i].endswith('OPAQUE') and 'texture' in prims[i]:
                print(f'{c:7d} px  {prims[i]}')
    # --probe=x,y;...: what is drawn at those pixels.
    for xy in [p for p in args.get('probe', '').split(';') if p]:
        x, y = map(int, xy.split(','))
        print(f'{x},{y}: {prims[owner[y, x]] if owner[y, x] >= 0 else "nothing"}')


def raster(color, depth, v, idx, uv0, uvl, img, lm, lm_entry, f, W, H, mode, owner, pid, va, am):
    near = 0.05
    z = v[:, 2]
    sx = W / 2 - f * v[:, 0] / np.maximum(z, 1e-6)
    sy = H / 2 - f * v[:, 1] / np.maximum(z, 1e-6)
    tz = z[idx]
    keep = (tz > near).all(1)
    tx, ty = sx[idx], sy[idx]
    keep &= (tx.max(1) >= 0) & (tx.min(1) < W) & (ty.max(1) >= 0) & (ty.min(1) < H)
    if lm_entry is not None:
        lms, lmo = np.array(lm_entry['mTextureScale']), np.array(lm_entry['mTextureOffset'])
    for t in np.nonzero(keep)[0]:
        a, b, c = idx[t]
        x0, x1 = int(max(0, tx[t].min())), int(min(W - 1, tx[t].max()) + 1)
        y0, y1 = int(max(0, ty[t].min())), int(min(H - 1, ty[t].max()) + 1)
        if x0 >= x1 or y0 >= y1:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        d = (sx[b] - sx[a]) * (sy[c] - sy[a]) - (sx[c] - sx[a]) * (sy[b] - sy[a])
        if abs(d) < 1e-12:
            continue
        w1 = ((gx - sx[a]) * (sy[c] - sy[a]) - (sx[c] - sx[a]) * (gy - sy[a])) / d
        w2 = ((sx[b] - sx[a]) * (gy - sy[a]) - (gx - sx[a]) * (sy[b] - sy[a])) / d
        w0 = 1 - w1 - w2
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not inside.any():
            continue
        # Perspective-correct weights.
        iz = np.array([1 / z[a], 1 / z[b], 1 / z[c]])
        bw = np.stack([w0[inside], w1[inside], w2[inside]], 1) * iz
        zz = 1 / bw.sum(1)
        bw *= zz[:, None]
        yy, xx = np.nonzero(inside)
        yy, xx = yy + y0, xx + x0
        front = zz < depth[yy, xx]
        if not front.any():
            continue
        yy, xx, zz, bw = yy[front], xx[front], zz[front], bw[front]
        texel = sample(img, bw @ uv0[[a, b, c]]) if img is not None else np.full((len(zz), 4), 0.7)
        alb = texel[:, :3]
        # A blended grayscale texture (sidecar colorMode 2) acts as its own
        # alpha: hiding the armour-stand glow in the oracle showed it only
        # brightens where its texture is light, whatever the vertex alpha.
        alpha = alb.mean(1) if am == 'BLEND-GRAY' else texel[:, 3] * (bw @ va[[a, b, c]])
        if am == 'MASK':
            keep = alpha >= 0.5
            yy, xx, zz, bw, alb, alpha = yy[keep], xx[keep], zz[keep], bw[keep], alb[keep], alpha[keep]
            if not len(zz):
                continue
        if lm is not None:
            u = (bw @ uvl[[a, b, c]]) * lms + lmo
            texel = bilinear(lm, u)
            rgb = texel[:, 2::-1] if mode.endswith('-bgr') else texel[:, :3]
            col = rgb if mode.startswith('lightmap') else alb * (0.35 + 1.6 * rgb)
        elif mode.startswith('lightmap'):
            col = np.full((len(zz), 3), 0.5)
        else:
            col = alb
        if am.startswith('BLEND'):
            color[yy, xx] = col * alpha[:, None] + color[yy, xx] * (1 - alpha[:, None])
            owner[yy, xx] = pid
            continue
        color[yy, xx] = col
        owner[yy, xx] = pid
        depth[yy, xx] = zz


main()
