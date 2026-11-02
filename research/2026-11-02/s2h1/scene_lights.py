#!/usr/bin/env python3
"""Which lights can feed Enlighten at run time, per S2 scene.

The exe gathers a light for Enlighten's input lighting only when it is
Moveable (EnvLight - Mobility 2) and its EnvLight - Enlighten Intensity is
above 0 (oracle s2h1: adv_beaconTownOutskirts gathers only
light_fxheckmouthFlash, mobility 2, Enlighten Intensity 1; Static torch fills
with Enlighten Intensity 1 and the Moveable sun with 0 are left out). This
scans .scene files for agents' overridden light keys (u64 key symbol then the
value, as in a PropertySet; defaults from module_env_light.prop: Mobility 1,
Enlighten Intensity 1, Type 0, Enabled true) and lists the candidates.
Approximate: each key is credited to the nearest preceding length-prefixed
agent name. Usage: scene_lights.py <dir with .scene/.enl names> [scene ...]
"""
import importlib.util, os, re, struct, sys

spec = importlib.util.spec_from_file_location('r', os.path.join(os.path.dirname(__file__), 'enl_reader.py'))
r = importlib.util.module_from_spec(spec); spec.loader.exec_module(r)
K = {n: struct.pack('<Q', r.crc64(n)) for n in (
    'EnvLight - Enlighten Intensity', 'EnvLight - Mobility', 'EnvLight - Type', 'EnvLight - Intensity', 'EnvLight - Enabled')}
NAME = re.compile(rb'([\x05-\x7f])\x00\x00\x00((?:light|Light|lightrig|fx_|obj_|cam_)[\x20-\x7e]{2,120})')


def scan(path):
    d = open(path, 'rb').read()
    names = [(m.start(), m.group(2)[:m.group(1)[0]].decode()) for m in NAME.finditer(d) if len(m.group(2)) >= m.group(1)[0]]
    pos = [p for p, _ in names]
    import bisect
    lights = {}
    for k, b in K.items():
        i = d.find(b)
        while i >= 0:
            j = bisect.bisect_right(pos, i) - 1
            if j >= 0:
                n = names[j][1]
                if k in ('EnvLight - Mobility', 'EnvLight - Type'):
                    v = struct.unpack_from('<I', d, i + 8)[0]
                elif k == 'EnvLight - Enabled':
                    v = d[i + 8]
                else:
                    v = struct.unpack_from('<f', d, i + 8)[0]
                lights.setdefault(n, {})[k] = v
            i = d.find(b, i + 1)
    return lights


def main():
    D = sys.argv[1]
    scenes = sys.argv[2:] or sorted(f[:-4] for f in os.listdir(D) if f.endswith('.enl'))
    total = 0
    for s in scenes:
        p = os.path.join(D, s + '.scene')
        if not os.path.exists(p):
            print(s, 'no scene'); continue
        L = scan(p)
        cand = []
        for n, v in sorted(L.items()):
            if 'EnvLight - Mobility' not in v and 'EnvLight - Enlighten Intensity' not in v and 'EnvLight - Type' not in v:
                continue
            mob = v.get('EnvLight - Mobility', 1); enl = v.get('EnvLight - Enlighten Intensity', 1.0)
            if mob == 2 and enl > 0:
                cand.append(f"{n}(type {v.get('EnvLight - Type', 0)}, I {v.get('EnvLight - Intensity', '-')}, enl {enl:g})")
        total += len(cand)
        print(f'{s}: {len(cand)} Moveable lights with Enlighten Intensity > 0' + (': ' + ', '.join(cand) if cand else ''))
    print('total', total)


main()
