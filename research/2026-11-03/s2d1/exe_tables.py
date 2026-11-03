#!/usr/bin/env python3
"""Decodes the effect, feature and effect-parameter tables Minecraft2.exe builds at start-up.

Input: the two memory dumps oracle/tables.gdb writes from the running game, and the exe (for the
strings the tables point to). Output: JSON with
  effects    id -> name, .fx file, defines, kind (0 scene, 1 particle, 2 shadow apply, 3 post, 4 simple,
             5 compute)   [EXE2 0x140127f50: 0xa8-byte records at 0x1410d3e30]
  features   bit -> define, short name, description   [EXE2 0x140127f50: 0x48-byte records at 0x1410d2680]
  parameters id -> name, class (0 constant buffer, 1 texture, 2 structured buffer), size in scalars
             [EXE2 0x14045c440: 0x28-byte records from 0x14111aa20]
  members    constant-buffer members: buffer id, name, value type, array count, scalar offset
             [EXE2 0x14045c440: 0x20-byte records after the parameters]

Usage: exe_tables.py <Minecraft2.exe> <fx_tables.bin> <param_tables.bin> <out.json>
Needs pefile.
"""
import json
import struct
import sys

import pefile

FX_BASE = 0x1410d2000
FEATURES = 0x1410d2680
EFFECTS = 0x1410d3e30
PARAM_BASE = 0x14111a000
PARAMS = 0x14111aa20


def main():
    exe, fxp, pp, outp = sys.argv[1:5]
    pe = pefile.PE(exe, fast_load=True)
    img = pe.get_memory_mapped_image()
    base = pe.OPTIONAL_HEADER.ImageBase

    def s(p):
        if not (base <= p < base + len(img)):
            return None
        o = p - base
        e = img.find(b'\0', o, o + 256)
        t = img[o:e]
        return t.decode('latin1') if t and all(32 <= c < 127 for c in t) else None

    fx = open(fxp, 'rb').read()
    effects = []
    for i in range(186):
        o = EFFECTS - FX_BASE + 0xa8 * i
        name, fname, defines = (s(v) for v in struct.unpack_from('<3Q', fx, o))
        effects.append({'id': i, 'name': name, 'file': fname, 'defines': defines,
                        'kind': struct.unpack_from('<i', fx, o + 0x24)[0]})
    features = []
    for i in range(83):
        o = FEATURES - FX_BASE + 0x48 * i
        q = struct.unpack_from('<9Q', fx, o)
        features.append({'bit': i, 'define': s(q[0]), 'short': s(q[2]), 'description': s(q[1])})

    pt = open(pp, 'rb').read()
    params, members = [], []
    o = PARAMS - PARAM_BASE
    while o + 40 <= len(pt):
        name = s(struct.unpack_from('<Q', pt, o)[0])
        if name is None:
            break
        _len, cls, _x, size, pid = struct.unpack_from('<IIiII', pt, o + 8)
        params.append({'id': pid, 'name': name, 'class': cls, 'size': size})
        o += 40
    while o + 32 <= len(pt):
        name = s(struct.unpack_from('<Q', pt, o)[0])
        if name is None:
            o += 8
            continue
        buf, vtype, usage, count, offset = struct.unpack_from('<5I', pt, o + 8)
        members.append({'name': name, 'buffer': buf, 'type': vtype, 'usage': usage, 'count': count,
                        'offset': offset})
        o += 32
    json.dump({'effects': effects, 'features': features, 'parameters': params, 'members': members},
              open(outp, 'w'), indent=1)
    print('effects %d, features %d, parameters %d, members %d' % (
        sum(1 for e in effects if e['name']), sum(1 for f in features if f['define']), len(params), len(members)))


if __name__ == '__main__':
    main()
