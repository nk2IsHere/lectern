# compare_targets.py <st dir> <replay dir> <last pass> [png dir]: each target the port's replay
# wrote (<replay>/ours/r<res>.bin) against the exe's same target at the end of the last pass up to
# <last pass> that drew into it (rdc_state.py's target dumps): per channel the largest difference in
# the format's own steps and how many pixels differ, and with a png dir exe | ours | diff images.
import json
import os
import sys
import zlib

import numpy as np

st, rp, last = sys.argv[1], sys.argv[2], int(sys.argv[3])
png = sys.argv[4] if len(sys.argv) > 4 else None
tex = json.load(open(st + '/tex.json'))
ends = {}
for line in open(st + '/frame.jsonl'):
    r = json.loads(line)
    if r['pass'] > last:
        break
    for t in r.get('targets', []):
        if t.get('mip', 0) == 0 and t.get('slice', 0) == 0:
            ends[t['res']] = t['file']


def decode(data, fmt, w, h):
    """Texels as (h, w, c) integer steps of the format, and a display image in [0, 1]."""
    if fmt in ('R8G8B8A8_UNORM', 'B8G8R8A8_UNORM'):
        a = np.frombuffer(data, np.uint8).reshape(h, w, 4).astype(np.int64)
        return a, a[..., :3] / 255.0
    if fmt == 'R11G11B10_FLOAT':
        u = np.frombuffer(data, np.uint32).reshape(h, w).astype(np.int64)
        st_ = np.stack([u & 0x7ff, (u >> 11) & 0x7ff, (u >> 22) & 0x3ff], -1)
        def f(bits, mbits):
            e = bits >> mbits
            m = bits & ((1 << mbits) - 1)
            return np.where(e == 0, m / (1 << mbits) * 2.0 ** -14, (1 + m / (1 << mbits)) * 2.0 ** (e - 15))
        img = np.stack([f(st_[..., 0], 6), f(st_[..., 1], 6), f(st_[..., 2], 5)], -1)
        return st_, np.clip(img, 0, 1) ** (1 / 2.2)
    if fmt == 'R32_FLOAT':
        v = np.frombuffer(data, np.float32).reshape(h, w)
        bits = np.frombuffer(data, np.int32).reshape(h, w).astype(np.int64)[..., None]
        lo, hi = np.nanmin(v), np.nanmax(v)
        return bits, np.repeat(((v - lo) / (hi - lo + 1e-30))[..., None], 3, -1)
    if fmt in ('R16G16B16A16_UNORM', 'R16G16B16A16_FLOAT'):
        a = np.frombuffer(data, np.uint16).reshape(h, w, 4).astype(np.int64)
        if fmt.endswith('UNORM'):
            return a, a[..., :3] / 65535.0
        return a, np.clip(np.frombuffer(data, np.float16).reshape(h, w, 4)[..., :3].astype(np.float64), 0, 1)
    return None, None


for f in sorted(os.listdir(rp + '/ours')):
    res = f[1:-4]
    t = tex.get(res)
    if t is None or res not in ends:
        print('%s: no exe target to compare' % f)
        continue
    ours = open('%s/ours/%s' % (rp, f), 'rb').read()
    exe = zlib.decompress(open('%s/target/%s' % (st, ends[res]), 'rb').read())
    w, h = t['w'], t['h']
    a, ia = decode(exe, t['fmt'], w, h)
    b, ib = decode(ours, t['fmt'], w, h)
    if a is None or b is None or a.shape != b.shape:
        print('%s %s: %d / %d bytes, not compared' % (f, t['fmt'], len(exe), len(ours)))
        continue
    d = np.abs(a - b)
    px = (d.max(-1) > 0).sum()
    print('%s %s %dx%d: %d px differ (%.3f%%), max per channel %s, >2 steps %d px' % (
        f, t['fmt'], w, h, px, 100.0 * px / (w * h), d.reshape(-1, d.shape[-1]).max(0).tolist(),
        (d.max(-1) > 2).sum()))
    if png:
        from PIL import Image
        os.makedirs(png, exist_ok=True)
        dm = np.clip(d.max(-1) * 32, 0, 255).astype(np.uint8)
        im = np.concatenate([(ia * 255).astype(np.uint8), (ib * 255).astype(np.uint8),
                             np.repeat(dm[..., None], 3, -1)], 1)
        Image.fromarray(im).save('%s/%s.png' % (png, f[:-4]))
