# Compare, in converted glTF clips, the "#root" animation layer with the pose layer's channels on the
# same joint node (joint 0). Answers: is kind-9 root data a duplicate of the pose's root bone?
# usage: python3 -I root_vs_pose.py <clip.glb> [...]
import sys, json, struct, math

def load(path):
    b = open(path, 'rb').read()
    assert b[:4] == b'glTF'
    off = 12; js = None; binc = b''
    while off < len(b):
        ln, typ = struct.unpack_from('<II', b, off); off += 8
        if typ == 0x4E4F534A: js = json.loads(b[off:off + ln])
        elif typ == 0x004E4942: binc = b[off:off + ln]
        off += ln
    return js, binc

def acc(js, binc, i):
    a = js['accessors'][i]; bv = js['bufferViews'][a['bufferView']]
    n = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[a['type']]
    o = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    vals = struct.unpack_from('<%df' % (n * a['count']), binc, o)
    return [vals[k * n:(k + 1) * n] for k in range(a['count'])]

def sample(times, vals, t):
    if t <= times[0][0]: return vals[0]
    if t >= times[-1][0]: return vals[-1]
    for k in range(len(times) - 1):
        if times[k][0] <= t <= times[k + 1][0]:
            u = (t - times[k][0]) / max(times[k + 1][0] - times[k][0], 1e-9)
            return tuple(a + (b - a) * u for a, b in zip(vals[k], vals[k + 1]))

for path in sys.argv[1:]:
    js, binc = load(path)
    anims = {a.get('name', ''): a for a in js.get('animations', [])}
    root = [a for n, a in anims.items() if n.endswith('#root')]
    pose = [a for n, a in anims.items() if '#' not in n]
    if not root or not pose:
        print(path, 'layers', list(anims)); continue
    rch = {(c['target']['node'], c['target']['path']): root[0]['samplers'][c['sampler']] for c in root[0]['channels']}
    pch = {(c['target']['node'], c['target']['path']): pose[0]['samplers'][c['sampler']] for c in pose[0]['channels']}
    for key, rs in rch.items():
        node = js['nodes'][key[0]].get('name')
        if key not in pch:
            print(path.split('/')[-1], 'root channel', node, key[1], 'NOT in pose layer'); continue
        ps = pch[key]
        rt, rv = acc(js, binc, rs['input']), acc(js, binc, rs['output'])
        pt, pv = acc(js, binc, ps['input']), acc(js, binc, ps['output'])
        T = max(rt[-1][0], pt[-1][0]); err = 0.0
        for k in range(41):
            t = T * k / 40
            a, b = sample(rt, rv, t), sample(pt, pv, t)
            if key[1] == 'rotation':
                d = abs(sum(x * y for x, y in zip(a, b))); d = min(1.0, d)
                err = max(err, math.degrees(2 * math.acos(d)))
            else:
                err = max(err, math.dist(a, b))
        print(path.split('/')[-1], node, key[1], 'max diff %.5f%s' % (err, ' deg' if key[1] == 'rotation' else ''))
