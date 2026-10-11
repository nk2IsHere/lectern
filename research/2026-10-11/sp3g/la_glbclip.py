"""Read a slice clip .glb (animation channels per joint) and print joint rotations at times.
usage: python3 -I glbclip.py <clip.glb> [t0 t1 ...] [--joints j1,j2] [--euler]
Prints per animated joint: key count, and the rotation (as angle/axis and XYZ euler deg) at the
requested times (linear/slerp sampling). Research aid; reads converted data only."""
import json, math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

def load(p):
    b = open(p, 'rb').read()
    magic, ver, ln = struct.unpack_from('<III', b, 0)
    off = 12; js = None; bin_ = None
    while off < ln:
        cl, ct = struct.unpack_from('<II', b, off)
        chunk = b[off + 8: off + 8 + cl]
        if ct == 0x4E4F534A: js = json.loads(chunk)
        elif ct == 0x004E4942: bin_ = chunk
        off += 8 + cl
    return js, bin_

def acc(js, bin_, i):
    a = js['accessors'][i]; bv = js['bufferViews'][a['bufferView']]
    n = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[a['type']]
    o = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    assert a['componentType'] == 5126
    st = bv.get('byteStride', 4 * n)
    return [struct.unpack_from('<%df' % n, bin_, o + k * st) for k in range(a['count'])]

def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx + ax*bw + ay*bz - az*by, aw*by - ax*bz + ay*bw + az*bx,
            aw*bz + ax*by - ay*bx + az*bw, aw*bw - ax*bx - ay*by - az*bz)

def slerp(a, b, t):
    d = sum(x*y for x, y in zip(a, b))
    if d < 0: b = tuple(-x for x in b); d = -d
    if d > 0.9995:
        r = tuple(x + (y - x) * t for x, y in zip(a, b))
    else:
        th = math.acos(d); s = math.sin(th)
        r = tuple((math.sin((1-t)*th)*x + math.sin(t*th)*y)/s for x, y in zip(a, b))
    n = math.sqrt(sum(x*x for x in r)); return tuple(x/n for x in r)

def sample(ts, vs, t, rot):
    if t <= ts[0]: return vs[0]
    if t >= ts[-1]: return vs[-1]
    for k in range(len(ts) - 1):
        if ts[k] <= t <= ts[k+1]:
            u = (t - ts[k]) / (ts[k+1] - ts[k]) if ts[k+1] > ts[k] else 0
            return slerp(vs[k], vs[k+1], u) if rot else tuple(x + (y-x)*u for x, y in zip(vs[k], vs[k+1]))

def aa(q):
    x, y, z, w = q
    if w < 0: x, y, z, w = -x, -y, -z, -w
    ang = 2 * math.degrees(math.acos(max(-1, min(1, w))))
    s = math.sqrt(max(0, 1 - w*w))
    ax = (x/s, y/s, z/s) if s > 1e-6 else (0, 0, 0)
    return ang, ax

def channels(p):
    js, bin_ = load(p)
    names = [n.get('name') for n in js['nodes']]
    out = {}
    for an in js.get('animations', []):
        for ch in an['channels']:
            s = an['samplers'][ch['sampler']]
            node = names[ch['target']['node']]
            path = ch['target']['path']
            ts = [x[0] for x in acc(js, bin_, s['input'])]
            vs = acc(js, bin_, s['output'])
            out[(node, path, an.get('name'))] = (ts, vs, an.get('name'))
    return js, out

if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    p = args[0]; times = [float(x) for x in args[1:]]
    sel = None
    for a in sys.argv:
        if a.startswith('--joints='): sel = set(a.split('=', 1)[1].split(','))
    js, ch = channels(p)
    nm = {}
    for a in sys.argv:
        if a.startswith('--skel='):
            import la_bonenames as bonenames, json as _j
            names, joints = bonenames.names_for(a.split('=', 1)[1])
            nm = {x['name']: n for n, x in zip(names, joints)}
    print('animations:', [a.get('name') for a in js.get('animations', [])], 'nodes', len(js['nodes']))
    for (node, path, _an), (ts, vs, an) in sorted(ch.items()):
        if sel and node not in sel and nm.get(node) not in sel: continue
        if path != 'rotation' and '--all' not in sys.argv: continue
        line = '%-18s %-11s n=%-3d [%s]' % (nm.get(node, node), path, len(ts), an.split('#')[-1])
        for t in times:
            v = sample(ts, vs, t, path == 'rotation')
            if path == 'rotation':
                ang, ax = aa(v)
                line += '  t=%.3f:%.1fdeg(%.2f,%.2f,%.2f)' % (t, ang, *ax)
            else:
                line += '  t=%.3f:(%.3f,%.3f,%.3f)' % (t, *v)
        print(line)
