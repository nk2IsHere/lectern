#!/usr/bin/env python3
"""Test vectors for the dynamic materials from Minecraft2.exe's own code in
the s2h2 emulator: a scene's systems as RenderEnlightenSystem builds them,
then rounds of material changes applied and updated as the input job does
(formats/s2/enlighten.md "Materials"). Writes <out>/<scene>/sys<i>.txt
(one line per round: the changes) and sys<i>.r<k>.bin (albedo, emissive,
transparency buffers without their 0x20-byte headers after round k; round 0
is the system as built).

usage: python3 -I mat_vectors.py <scene.enl> <out dir> [rounds] [mat.log]
needs unicorn, pefile (enl_emu.py)."""
import os
import re
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../2026-11-02/s2h2'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import enl_emu  # noqa: E402
from portable_rng import Rng  # noqa: E402



def main():
    path, out = sys.argv[1], sys.argv[2]
    rounds = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    log = sys.argv[4] if len(sys.argv) > 4 else None
    name = os.path.basename(path).rsplit('.', 1)[0]
    od = os.path.join(out, name)
    os.makedirs(od, exist_ok=True)
    e = enl_emu.Emu()
    systems, _ = enl_emu.load_scene(e, path)
    captured = []
    if log:
        for line in open(log):
            m = re.match(r'Q(\d) u=\d+ inst=([0-9a-f]+) mat=([0-9a-f]+) (?:c=(\S+) (\S+) (\S+) (\S+)|t=(\S+))', line)
            if m:
                k = int(m.group(1))
                if k == 2:
                    v = [struct.unpack('<f', struct.pack('<I', int(m.group(8), 16)))[0], 0, 0, 0]
                else:
                    c = [struct.unpack('<f', struct.pack('<I', int(m.group(i), 16)))[0] for i in range(4, 8)]
                    v = [struct.unpack('<f', struct.pack('<f', c[i] * c[3]))[0] for i in range(3)] + [1.0]
                captured.append((k, int(m.group(2), 16), int(m.group(3), 16), v))
    rng = Rng(7)
    ALL = enl_emu.ALL_GUID
    for s in systems:
        mg_ptr = e.r64(s.cawm + 0x20)
        hdr = e.read(mg_ptr, 0x28)
        ni, oi = struct.unpack_from('<II', hdr, 4)
        nm, om = struct.unpack_from('<II', hdr, 0x1c)
        insts = [struct.unpack('<Q', e.read(mg_ptr + oi + 24 * i + 8, 8))[0] for i in range(ni)]
        mats = [struct.unpack('<Q', e.read(mg_ptr + om + 24 * i + 8, 8))[0] for i in range(nm)]
        sizes = [e.call(f, s.iw) & 0xffffffff for f in (0x140b0a710, 0x140b0a7f0, 0x140b0a8f0)]
        bufs = (s.albedo, s.emissive, s.transparency)
        arr = e.alloc(16 * max(s.n_material_guids, 1))
        gi, gm, col = e.alloc(16), e.alloc(16), e.alloc(16)
        lines = []

        def dump(k):
            with open(os.path.join(od, f'sys{s.index}.r{k}.bin'), 'wb') as f:
                for b, n in zip(bufs, sizes):
                    f.write(e.read(b + 0x20, n - 0x20))
        dump(0)
        for r in range(1, rounds + 1):
            if r == 1 and captured:
                cmds = list(captured)
            else:
                cmds = []
                for _ in range(rng.below(40) + 1):
                    k = rng.below(3)
                    inst = insts[rng.below(len(insts))] if rng.unit() < 0.9 else rng.u64()
                    mat = mats[rng.below(len(mats))] if rng.unit() < 0.9 else rng.u64()
                    if k == 2:
                        pick = rng.below(4)
                        x = [0.0, 1.0][pick] if pick < 2 else (
                            rng.unit() if pick == 2 else -0.5 + 2.0 * rng.unit())
                        v = [x, 0, 0, 0]
                    elif k == 0:
                        v = [rng.unit() if rng.below(2) == 0 else -0.2 + 1.5 * rng.unit()
                             for _ in range(3)] + [1.0]
                    else:
                        sc = [1e-6, 1e-3, 1.0, 50.0, 1e5][rng.below(5)]
                        v = [rng.unit() * sc for _ in range(3)] + [1.0]
                    v = [struct.unpack('<f', struct.pack('<f', x))[0] for x in v]
                    cmds.append((k, inst, mat, v))
            for k, inst, mat, v in cmds:
                e.w64(gi, 0); e.w64(gi + 8, inst); e.w64(gm, 3); e.w64(gm + 8, mat)
                if k == 2:
                    e.call(0x140b0cc70, s.dynmat, s.cawm, gi, ALL, gm, struct.unpack('<I', struct.pack('<f', v[0]))[0], arr)
                else:
                    e.write(col, struct.pack('<4f', *v))
                    e.call(0x140b0ca30 if k == 0 else 0x140b0cb50, s.dynmat, s.cawm, gi, ALL, gm, col, arr)
            fl = struct.unpack('<3I', e.read(s.dynmat + 0xc, 12))
            for bit, fn, b in zip(fl, (0x140b0cd90, 0x140b0d680, 0x140b0d750), bufs):
                if bit & 1:
                    e.call(fn, s.dynmat, s.cawm, b)
            lines.append(' '.join('%d:%016x:%016x:%s' % (k, i, m, ','.join('%08x' % struct.unpack('<I', struct.pack('<f', x))[0] for x in v)) for k, i, m, v in cmds))
            dump(r)
        with open(os.path.join(od, f'sys{s.index}.txt'), 'w') as f:
            f.write('\n'.join(lines) + '\n')
        print(name, 'system', s.index, 'rounds', rounds, 'errors', e.errors)


if __name__ == '__main__':
    main()
