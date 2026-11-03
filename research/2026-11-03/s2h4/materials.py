#!/usr/bin/env python3
"""The Enlighten material values Minecraft2.exe queues per mesh agent and
material, resolved from a slice the way the exe's material instance does
(docs/formats/s2/enlighten.md "Materials"), checked against a mat.gdb log.

usage: python3 -I materials.py <slice dir> <scene> [mat.log]
"""
import json
import math
import re
import struct
import sys

P = 0x42F0E1EBA9EA3693
M = (1 << 64) - 1
T = []
for i in range(256):
    c = i << 56
    for _ in range(8):
        c = ((c << 1) ^ P) & M if c & (1 << 63) else (c << 1) & M
    T.append(c)


def crc(s):
    c = 0
    for b in s.lower().encode():
        c = T[((c >> 56) ^ b) & 255] ^ ((c << 8) & M)
    return c


KEYS = {k: crc('Material - Enlighten ' + k) for k in (
    'Albedo Color', 'Albedo Intensity', 'Emissive Color', 'Emissive Intensity', 'Transparency')}


def f32(x):
    return struct.unpack('<f', struct.pack('<f', x))[0]


def lin(c):
    return f32(math.pow(f32(c), f32(2.2)))


class Slice:
    def __init__(self, root):
        self.root = root
        self._props = {}
        self._mats = {}

    def prop(self, name):
        if name not in self._props:
            try:
                self._props[name] = json.load(open(f'{self.root}/json/prop/{name}.json'))['root']
            except FileNotFoundError:
                self._props[name] = None
        return self._props[name]

    def material_data(self, name):
        """T3MaterialData of a material .prop (runtime map) or None."""
        if name not in self._mats:
            try:
                d = json.load(open(f'{self.root}/materials/{name}.json'))
                self._mats[name] = d['materials'][0]['material']['material']
            except (FileNotFoundError, KeyError, IndexError):
                self._mats[name] = None
        return self._mats[name]

    def chain_value(self, props, parents, key):
        """A key through a property set and its parents, depth first."""
        sym = '%016x' % (crc(key) if isinstance(key, str) else key)
        for p in props:
            if p['key'].get('$sym') == sym or (isinstance(key, str) and p['key'].get('name') == key):
                return p['value']
        for par in parents:
            r = self.prop(par)
            if r is None:
                continue
            v = self.chain_value(r['props'], [x.get('file') for x in r['parents']], key)
            if v is not None:
                return v
        return None


def runtime_name(sl, own, parents, key):
    """The exe's lookup: the material's own runtime map, then each parent
    material's, depth first."""
    for rp in (own or {}).get('mRuntimeProperties', []):
        if int(rp['mName']['$sym'], 16) == key:
            return int(rp['mRuntimeName']['$sym'], 16)
    for par in parents:
        md = sl.material_data(par)
        r = sl.prop(par)
        pp = [x.get('file') for x in r['parents']] if r else []
        n = runtime_name(sl, md, pp, key)
        if n:
            return n
    return 0


def gltf(p):
    b = open(p, 'rb').read()
    n = struct.unpack_from('<I', b, 12)[0]
    return json.loads(b[20:20 + n])


def resolve(sl, scene):
    fs = json.load(open(f'{sl.root}/scenes/{scene}.fscene'))
    out = {}
    for node in fs['nodes'].values():
        comps = {c['type']: c['properties'] for c in node.get('components', [])}
        ag = comps.get('telltale.agent')
        if not ag or not ag.get('meshes'):
            continue
        name = node['name']
        akeys = comps.get('telltale.keys', {}).get('keys', {}).get('map', {})
        aparents = [x['s'] for x in ag['props']['list']]
        for m in ag['meshes']['list']:
            mesh = m['s'].rsplit('.', 1)[0]
            try:
                g = gltf(f'{sl.root}/meshes/{mesh}.glb')
                mj = json.load(open(f'{sl.root}/materials/{mesh}.d3dmesh.json'))
            except FileNotFoundError:
                continue
            for gm, mm in zip(g.get('materials', []), mj['materials']):
                mp = gm['extras'].get('material', {})
                props = [{'key': {'name': k} if not re.fullmatch('[0-9a-f]{16}', k) else {'$sym': k},
                          'value': v['value']} for k, v in mp.get('properties', {}).items()]
                parents = mp.get('parents', [])
                own = mm['material']['material']
                vals = {}
                for k, key in KEYS.items():
                    rn = runtime_name(sl, own, parents, key)
                    v = None
                    if rn:
                        hk = '%016x' % rn
                        if hk in akeys:
                            v = akeys[hk]
                            v = [x['d'] for x in v['list']] if 'list' in v else v.get('d')
                        else:
                            v = sl.chain_value([], aparents, rn)
                    if v is None:
                        v = sl.chain_value(props, parents, 'Material - Enlighten ' + k)
                    vals[k] = v
                out[(crc(name), int(mm['resource'], 16))] = (name, mesh, vals)
    return out


def queued(vals):
    a, ai = vals['Albedo Color'], vals['Albedo Intensity']
    e, ei = vals['Emissive Color'], vals['Emissive Intensity']
    alb = [f32(lin(c) * ai) for c in a[:3]]
    emi = [f32(lin(c) * ei) for c in e[:3]]
    return alb, emi, f32(vals['Transparency'])


def bits(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def main():
    sl = Slice(sys.argv[1])
    res = resolve(sl, sys.argv[2])
    print('resolved', len(res))
    if len(sys.argv) < 4:
        return
    ok = bad = miss = 0
    for line in open(sys.argv[3]):
        m = re.match(r'Q(\d) u=\d+ inst=([0-9a-f]+) mat=([0-9a-f]+) (?:c=(\S+) (\S+) (\S+) (\S+)|t=(\S+))', line)
        if not m:
            continue
        k, inst, mat = m.group(1), int(m.group(2), 16), int(m.group(3), 16)
        r = res.get((inst, mat))
        if r is None:
            miss += 1
            continue
        alb, emi, t = queued(r[2])
        if k == '2':
            got = [int(m.group(8), 16)]
            want = [bits(t)]
        else:
            c = [struct.unpack('<f', struct.pack('<I', int(m.group(i), 16)))[0] for i in range(4, 8)]
            got = [bits(f32(c[i] * c[3])) for i in range(3)]
            want = [bits(x) for x in (alb if k == '0' else emi)]
        if got == want:
            ok += 1
        else:
            bad += 1
            if bad < 10:
                print('DIFF', k, r[0], r[1], hex(mat), got, want, r[2])
    print('match', ok, 'differ', bad, 'not resolved', miss)


if __name__ == '__main__':
    main()
