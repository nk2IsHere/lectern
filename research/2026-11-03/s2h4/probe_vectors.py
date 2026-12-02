#!/usr/bin/env python3
"""The probe solve of Minecraft2.exe's own code on random input lighting:
writes <out>/emu_ilb_<k>.bin (each system's input lighting buffer, header
included) and <out>/emu_probe_<i>.bin (each probe set's L1 SH) for the
crate's `probe_vs` example.

usage: python3 -I probe_vectors.py <scene.enl> <out dir> [seed]
needs unicorn, pefile (enl_emu.py)."""
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../2026-11-02/s2h2'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import enl_emu  # noqa: E402
from portable_rng import Rng  # noqa: E402

e = enl_emu.Emu()
systems, probes = enl_emu.load_scene(e, sys.argv[1])
out = sys.argv[2]
os.makedirs(out, exist_ok=True)
rng = Rng(int(sys.argv[3]) if len(sys.argv) > 3 else 1)


def value():
    pick = rng.below(3)
    return 0.0 if pick == 0 else rng.unit() * (1.0 if pick == 1 else 8.0)


for s in systems:
    n = (s.ilb_size - 32) // 16
    vals = [value() for _ in range(4 * n)]
    e.write(s.ilb + 32, struct.pack('<%df' % (4 * n), *vals))
    open(os.path.join(out, 'emu_ilb_%d.bin' % s.index), 'wb').write(e.read(s.ilb, s.ilb_size))
for i, blob in enumerate(probes):
    ps = enl_emu.ProbeSet(e, blob)
    r, sh = enl_emu.solve_probes(e, ps, [s.ilb for s in systems])
    open(os.path.join(out, 'emu_probe_%d.bin' % i), 'wb').write(sh)
    print('probe set', i, 'result', r, len(sh) // 48, 'probes')
