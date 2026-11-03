"""S2a probe: a small software renderer for our converted GLBs, so a mesh's
positions, normals, UVs and skinning can be looked at without the player.

It reads the GLB's nodes, skins, accessors and base-colour textures (PNG,
decoded with ffmpeg), skins vertices on the CPU (optionally with extra joint
rotations), and rasterises with a z-buffer in an orthographic view.
Modes: albedo (texture × a little lambert), normal (n·0.5+0.5), lightmap
(a given image through a UV set and a scale/offset), albedo*lightmap, uv
(the chosen UV set as red/green).

python3 -I render_glb.py <file.glb> <out.png> [--mode=albedo] [--size=512]
    [--yaw=0] [--pitch=0] [--uv=<TEXCOORD index>] [--lightmap=<png>]
    [--lmscale=sx,sy] [--lmoffset=ox,oy] [--pose=<joint>:<axis>:<degrees>,...]
    [--hide=<substring>,...] [--clip=<fraction of depth>]
    [--lmflip=none|chart|atlas]
<joint> is a node index, or `arm`/`head` to pick the highest joint that
the named mesh's vertices use.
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


def load(path):
    b = open(path, 'rb').read()
    n = struct.unpack_from('<I', b, 12)[0]
    j = json.loads(b[20:20 + n])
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


def quat_mat(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w), 0],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w), 0],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y), 0],
        [0, 0, 0, 1]])


def local(node, extra):
    if 'matrix' in node:
        m = np.array(node['matrix']).reshape(4, 4).T
    else:
        t = np.eye(4)
        t[:3, 3] = node.get('translation', [0, 0, 0])
        r = quat_mat(node.get('rotation', [0, 0, 0, 1]))
        s = np.diag(node.get('scale', [1, 1, 1]) + [1])
        m = t @ r @ s
    if extra is not None:
        m = m @ extra
    return m


def worlds(j, extras):
    out = {}
    parents = {}
    for i, n in enumerate(j['nodes']):
        for c in n.get('children', []):
            parents[c] = i

    def w(i):
        if i not in out:
            m = local(j['nodes'][i], extras.get(i))
            out[i] = w(parents[i]) @ m if i in parents else m
        return out[i]

    for i in range(len(j['nodes'])):
        w(i)
    return out, parents


def image(path):
    probe = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-f', 'rawvideo', '-pix_fmt', 'rgba', '-'],
                           check=True, capture_output=True)
    info = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                           'stream=width,height', '-of', 'csv=p=0', path], check=True, capture_output=True)
    w, h = map(int, info.stdout.decode().strip().split(','))
    return np.frombuffer(probe.stdout, np.uint8).reshape(h, w, 4).astype(np.float64) / 255


def sample(img, uv):
    h, w, _ = img.shape
    x = np.mod(np.floor(uv[:, 0] * w).astype(int), w)
    y = np.mod(np.floor(uv[:, 1] * h).astype(int), h)
    return img[y, x]


def rot(axis, deg):
    a = math.radians(deg) / 2
    v = {'x': (1, 0, 0), 'y': (0, 1, 0), 'z': (0, 0, 1)}[axis]
    return quat_mat((v[0] * math.sin(a), v[1] * math.sin(a), v[2] * math.sin(a), math.cos(a)))


def main():
    args = dict(a[2:].split('=', 1) for a in sys.argv[3:] if '=' in a)
    path, outp = sys.argv[1], sys.argv[2]
    mode = args.get('mode', 'albedo')
    size = int(args.get('size', 512))
    j, binb = load(path)
    base = os.path.dirname(path)
    hide = [h for h in args.get('hide', '').split(',') if h]
    extras = {}
    for spec in [p for p in args.get('pose', '').split(',') if p]:
        who, axis, deg = spec.split(':')
        if who.isdigit():
            node = int(who)
        else:
            node = pick_joint(j, binb, who)
        extras[node] = rot(axis, float(deg))
    world, parents = worlds(j, extras)
    rest, _ = worlds(j, {})
    tris = []
    for ni, n in enumerate(j['nodes']):
        if 'mesh' not in n or any(h in n.get('name', '') for h in hide):
            continue
        mesh = j['meshes'][n['mesh']]
        for p in mesh['primitives']:
            at = p['attributes']
            pos = accessor(j, binb, at['POSITION'])
            nrm = accessor(j, binb, at['NORMAL']) if 'NORMAL' in at else np.tile([0, 1, 0], (len(pos), 1))
            if 'skin' in n and 'JOINTS_0' in at:
                skin = j['skins'][n['skin']]
                ibm = accessor(j, binb, skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
                mats = np.stack([world[jn] @ ibm[k] for k, jn in enumerate(skin['joints'])])
                js = accessor(j, binb, at['JOINTS_0']).astype(int)
                ws = accessor(j, binb, at['WEIGHTS_0'])
                m = np.einsum('vk,vkab->vab', ws, mats[js])
            else:
                m = np.broadcast_to(world[ni], (len(pos), 4, 4))
            hp = np.concatenate([pos, np.ones((len(pos), 1))], 1)
            wp = np.einsum('vab,vb->va', m, hp)[:, :3]
            wn = np.einsum('vab,vb->va', m[:, :3, :3], nrm)
            wn /= np.maximum(np.linalg.norm(wn, axis=1, keepdims=True), 1e-9)
            idx = accessor(j, binb, p['indices']).astype(int).reshape(-1, 3)
            uvi = int(args.get('uv', -1))
            uv0 = accessor(j, binb, at['TEXCOORD_0']) if 'TEXCOORD_0' in at else np.zeros((len(pos), 2))
            uvl = accessor(j, binb, at[f'TEXCOORD_{uvi}']) if uvi >= 0 and f'TEXCOORD_{uvi}' in at else None
            mat = j['materials'][p['material']] if 'material' in p else {}
            tex = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
            img = None
            if tex is not None:
                uri = j['images'][j['textures'][tex['index']]['source']]['uri']
                f = os.path.normpath(os.path.join(base, uri))
                img = image(f) if os.path.exists(f) else None
            tris.append((wp, wn, idx, uv0, uvl, img))
    allp = np.concatenate([t[0] for t in tris])
    yaw, pitch = math.radians(float(args.get('yaw', 0))), math.radians(float(args.get('pitch', 0)))
    # Camera looks down −z after the rotation; x right, y up.
    ry = np.array([[math.cos(yaw), 0, math.sin(yaw)], [0, 1, 0], [-math.sin(yaw), 0, math.cos(yaw)]])
    rx = np.array([[1, 0, 0], [0, math.cos(pitch), -math.sin(pitch)], [0, math.sin(pitch), math.cos(pitch)]])
    view = rx @ ry
    vp = allp @ view.T
    lo, hi = vp.min(0), vp.max(0)
    scale = (size - 8) / max(hi[0] - lo[0], hi[1] - lo[1])
    cx, cy = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    color = np.zeros((size, size, 3))
    color[:] = 0.15
    depth = np.full((size, size), -np.inf)
    lm = image(args['lightmap']) if 'lightmap' in args else None
    lms = np.array([float(v) for v in args.get('lmscale', '1,1').split(',')])
    flip = args.get('lmflip', 'none')
    lmo = np.array([float(v) for v in args.get('lmoffset', '0,0').split(',')])
    # --clip=f drops the nearest fraction f of the scene's depth (a ceiling).
    allz = vp[:, 2]
    zcut = allz.max() - float(args.get('clip', 0)) * (allz.max() - allz.min())
    light = np.array([0.4, 0.7, 0.6])
    light /= np.linalg.norm(light)
    for wp, wn, idx, uv0, uvl, img in tris:
        sp = wp @ view.T
        sx = (sp[:, 0] - cx) * scale + size / 2
        sy = size / 2 - (sp[:, 1] - cy) * scale
        sz = sp[:, 2]
        for a, b, c in idx:
            x0, x1 = int(max(0, min(sx[a], sx[b], sx[c]))), int(min(size - 1, max(sx[a], sx[b], sx[c])) + 1)
            y0, y1 = int(max(0, min(sy[a], sy[b], sy[c]))), int(min(size - 1, max(sy[a], sy[b], sy[c])) + 1)
            if x0 >= x1 or y0 >= y1:
                continue
            gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            d = (sx[b] - sx[a]) * (sy[c] - sy[a]) - (sx[c] - sx[a]) * (sy[b] - sy[a])
            if abs(d) < 1e-12:
                continue
            w1 = ((gx - sx[a]) * (sy[c] - sy[a]) - (sx[c] - sx[a]) * (gy - sy[a])) / d
            w2 = ((sx[b] - sx[a]) * (gy - sy[a]) - (gx - sx[a]) * (sy[b] - sy[a])) / d
            w0 = 1 - w1 - w2
            z = w0 * sz[a] + w1 * sz[b] + w2 * sz[c]
            inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0) & (z <= zcut)
            if not inside.any():
                continue
            yy, xx = np.nonzero(inside)
            yy, xx = yy + y0, xx + x0
            zi = z[inside]
            front = zi > depth[yy, xx]
            if not front.any():
                continue
            yy, xx, zi = yy[front], xx[front], zi[front]
            bw = np.stack([w0[inside][front], w1[inside][front], w2[inside][front]], 1)
            n = bw @ wn[[a, b, c]]
            n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
            uv = bw @ uv0[[a, b, c]]
            alb = sample(img, uv)[:, :3] if img is not None else np.full((len(uv), 3), 0.8)
            shade = 0.45 + 0.55 * np.clip(n @ light, 0, 1)
            if mode == 'normal':
                col = n * 0.5 + 0.5
            elif mode == 'uv':
                u = bw @ (uvl if uvl is not None else uv0)[[a, b, c]]
                col = np.stack([np.mod(u[:, 0], 1), np.mod(u[:, 1], 1), np.zeros(len(u))], 1)
            elif mode in ('lightmap', 'albedo*lightmap') and uvl is not None and lm is not None:
                u = bw @ uvl[[a, b, c]]
                if flip == 'chart':
                    u = np.stack([u[:, 0], 1 - u[:, 1]], 1)
                u = u * lms + lmo
                if flip == 'atlas':
                    u = np.stack([u[:, 0], 1 - u[:, 1]], 1)
                lmc = sample(lm, u)[:, :3]
                col = lmc if mode == 'lightmap' else np.clip(alb * lmc * 2, 0, 1)
            else:
                col = alb * shade[:, None]
            color[yy, xx] = col
            depth[yy, xx] = zi
    out = (np.clip(color, 0, 1) * 255).astype(np.uint8)
    out = np.concatenate([out, np.full((size, size, 1), 255, np.uint8)], 2)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', f'{size}x{size}',
                    '-i', '-', outp], input=out.tobytes(), check=True)


def pick_joint(j, binb, which):
    # The highest joint (fewest ancestors) used with weight by the first
    # mesh whose name contains `armRight`/`armLeft`/`head`.
    key = {'arm': 'armLeft', 'armr': 'armRight', 'head': 'head'}[which]
    parents = {}
    for i, n in enumerate(j['nodes']):
        for c in n.get('children', []):
            parents[c] = i

    def depth(i):
        return 0 if i not in parents else 1 + depth(parents[i])

    for n in j['nodes']:
        if key in n.get('name', '') and 'skin' in n:
            skin = j['skins'][n['skin']]
            p = j['meshes'][n['mesh']]['primitives'][0]['attributes']
            js = accessor(j, binb, p['JOINTS_0']).astype(int)
            ws = accessor(j, binb, p['WEIGHTS_0'])
            used = {skin['joints'][k] for k in np.unique(js[ws > 0.5])}
            return min(used, key=depth)
    raise SystemExit(f'no mesh for {which}')


main()
