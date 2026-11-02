#!/usr/bin/env python3
"""Decode the S2 oracle's Enlighten dumps (oracle/gdb/irr2.gdb): per-system
output textures (RGBM x8, slice 0 irradiance, slice 1 directional) and input
lighting buffers (32-byte header: system index, GUID, count, size, precision;
then float4 per entry). Usage: decode_dumps.py <dir> [png-dir]. Needs numpy (+ Pillow for PNGs)."""
import glob, re, struct, sys
import numpy as np

def main():
    d = sys.argv[1]
    png = sys.argv[2] if len(sys.argv) > 2 else None
    dims = {}
    for line in open(f'{d}/gdb.log', errors='replace'):
        m = re.search(r'SYS frame=\d+ n=(\d+) .* w=(\d+) h=(\d+)', line)
        if m:
            dims[int(m[1])] = (int(m[2]), int(m[3]))
    for f in sorted(glob.glob(f'{d}/out_f*.bin')):
        k = int(re.search(r'_(\d+)\.bin$', f)[1]); w, h = dims[k]
        s = np.frombuffer(open(f, 'rb').read(), np.uint8).reshape(2, h, w, 4).astype(np.float64)
        rgb = s[0, ..., :3] / 255 * s[0, ..., 3:4] / 255 * 8
        lit = rgb.max(axis=2) > 0
        print(f'{f.split("/")[-1]} {w}x{h} irradiance mean {rgb.mean(axis=(0,1)).round(4)} max {rgb.max():.3f} lit {lit.mean():.3f}')
        if png:
            from PIL import Image
            im = np.clip(np.sqrt(rgb / max(rgb.max(), 1e-6)) * 255, 0, 255).astype(np.uint8)
            Image.fromarray(im).resize((w * 3, h * 3), Image.NEAREST).save(f'{png}/{f.split("/")[-1][:-4]}.png')
    for f in sorted(glob.glob(f'{d}/ilb_f*.bin')):
        b = open(f, 'rb').read()
        idx, _, g, _, cnt, size, prec, _ = struct.unpack_from('<8I', b, 0)
        v = np.frombuffer(b[0x20:], np.float32).reshape(-1, 4)
        nz = (np.abs(v[:, :3]).max(axis=1) > 0)
        print(f'{f.split("/")[-1]} sys {idx} guid {g:08x} count {cnt} size {size} prec {prec} entries {len(v)} mean {v.mean(axis=0).round(4)} max {v.max(axis=0).round(3)} nonzero {nz.sum()}')

main()
