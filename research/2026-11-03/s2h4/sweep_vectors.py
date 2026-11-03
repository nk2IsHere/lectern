#!/usr/bin/env python3
"""The whole per-frame chain of a scene by Minecraft2.exe's own Enlighten
code in the s2h2 emulator, over a light change: a point light at the centre
of system 0's input workspace (radius reaching every system, colour (2, 1.5,
1), Distance Falloff 2) for three frames, then its colour halved for two;
every system's input lighting, solve and bounce per frame, materials as
RenderEnlightenSystem builds them. Writes <out>/<scene>/light.txt (x y z
radius) and f<k>_sys<i>.bin (both output slices after frame k).

usage: python3 -I sweep_vectors.py <scene.enl> <out dir>
needs unicorn, pefile (enl_emu.py)."""
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../2026-11-02/s2h2'))
import enl_emu  # noqa: E402

path, out = sys.argv[1], sys.argv[2]
name = os.path.basename(path).rsplit('.', 1)[0]
od = os.path.join(out, name)
os.makedirs(od, exist_ok=True)
e = enl_emu.Emu()
systems, _ = enl_emu.load_scene(e, path)


def box(s):
    # InputWorkspacePrecomp is the input workspace's first block
    pre = e.r64(s.iw + 0x10)
    return struct.unpack('<3f', e.read(pre, 12)), struct.unpack('<3f', e.read(pre + 16, 12))


lo = [min(box(s)[0][i] for s in systems) for i in range(3)]
hi = [max(box(s)[1][i] for s in systems) for i in range(3)]
(c0, c1) = box(systems[0])
pos = [(c0[i] + c1[i]) * 0.5 for i in range(3)]
radius = max(sum((hi[i] - lo[i]) ** 2 for i in range(3)) ** 0.5, 1.0)
f32 = lambda x: struct.unpack('<f', struct.pack('<f', x))[0]  # noqa: E731
pos = [f32(x) for x in pos]
radius = f32(radius)
open(os.path.join(od, 'light.txt'), 'w').write('%r %r %r %r\n' % (pos[0], pos[1], pos[2], radius))
table = e.alloc(64)
e.call(0x140b15270, table, xmm={1: enl_emu.f32(2.0)})


def light(scale):
    b = bytearray(0x40)
    struct.pack_into('<II', b, 0, 1, 0x7f00)
    struct.pack_into('<4f', b, 0x10, pos[0], pos[1], pos[2], 1.0)
    struct.pack_into('<4f', b, 0x20, 2.0 * scale, 1.5 * scale, 1.0 * scale, 1.0)
    struct.pack_into('<ff', b, 0x30, 0.0, radius)
    struct.pack_into('<Q', b, 0x38, table)
    return bytes(b)


ilbs = [s.ilb for s in systems]
for k, scale in enumerate([1, 1, 1, 0.5, 0.5]):
    for s in systems:
        enl_emu.input_lighting(e, s, [light(scale)])
    for s in systems:
        r, o = enl_emu.solve(e, s, ilbs)
        enl_emu.bounce_update(e, s)
        open(os.path.join(od, 'f%d_sys%d.bin' % (k, s.index)), 'wb').write(o)
    print(name, 'frame', k, 'done', flush=True)
print(name, 'errors', e.errors)
