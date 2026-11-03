"""S2a probe: compares our texture decode with reference decoders.

For each `<base>.f<format>.<w>x<h>.raw` from tex_reference_dump.dart it
decodes the stored bytes with a reference and compares with
`<base>.ours.rgba` texel by texel: ffmpeg's DDS decoder for RGBA8, ARGB8
and L8; a numpy decoder written from the D3D block-compression spec for
BC1 and BC3 (ffmpeg's BC result is reported beside it); numpy's IEEE half
for RGBA16F; D3D's channel rules for A8 and RG8. With
--sbs=<dir> it writes ours | reference | difference (×8) PNGs for mip 0.
python3 -I tex_reference_check.py <dump dir> [--sbs=<dir>]
"""
import glob
import os
import re
import struct
import subprocess
import sys
import tempfile

import numpy as np

DDSD = 0x1 | 0x2 | 0x4 | 0x1000  # caps, height, width, pixelformat
RGB, ALPHA, ALPHAONLY, FOURCC, LUM = 0x40, 0x1, 0x2, 0x4, 0x20000


def pixelformat(fmt):
    # (flags, fourcc, bits, r, g, b, a) per T3SurfaceFormat code.
    return {
        0x40: (FOURCC, b'DXT1', 0, 0, 0, 0, 0),
        0x42: (FOURCC, b'DXT5', 0, 0, 0, 0, 0),
        0x0A: (RGB | ALPHA, b'\0' * 4, 32, 0xFF, 0xFF00, 0xFF0000, 0xFF000000),
        0x00: (RGB | ALPHA, b'\0' * 4, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000),
        0x10: (ALPHAONLY, b'\0' * 4, 8, 0, 0, 0, 0xFF),
        0x11: (LUM, b'\0' * 4, 8, 0xFF, 0, 0, 0),
        0x09: (RGB, b'\0' * 4, 16, 0xFF, 0xFF00, 0, 0),
    }[fmt]


def dds(fmt, w, h, data):
    flags, fourcc, bits, r, g, b, a = pixelformat(fmt)
    head = struct.pack('<4sIIIIIII44s', b'DDS ', 124, DDSD, h, w, 0, 0, 1, b'\0' * 44)
    pf = struct.pack('<II4sIIIII', 32, flags, fourcc, bits, r, g, b, a)
    caps = struct.pack('<IIIII', 0x1000, 0, 0, 0, 0)
    return head + pf + caps + data


def ffmpeg_rgba(path, w, h):
    out = subprocess.run(
        ['ffmpeg', '-v', 'error', '-i', path, '-f', 'rawvideo', '-pix_fmt', 'rgba', '-'],
        check=True, capture_output=True).stdout
    return np.frombuffer(out, np.uint8).reshape(h, w, 4)


def expand(v, bits):
    # Bit replication, as GPUs widen 5- and 6-bit endpoints.
    return (v << (8 - bits)) | (v >> (2 * bits - 8))


def bc_spec(fmt, w, h, data):
    """BC1/BC3 per the D3D block-compression spec, written from the spec
    with numpy: endpoints widened by bit replication, interpolants rounded
    to nearest; BC3 colour blocks always use four colours."""
    size = 8 if fmt == 0x40 else 16
    bw, bh = (w + 3) // 4, (h + 3) // 4
    blk = np.frombuffer(data, np.uint8, bw * bh * size).reshape(bh * bw, size).astype(np.int64)
    col = blk[:, size - 8:]
    c0 = col[:, 0] | (col[:, 1] << 8)
    c1 = col[:, 2] | (col[:, 3] << 8)
    idx = col[:, 4] | (col[:, 5] << 8) | (col[:, 6] << 16) | (col[:, 7] << 24)

    def rgb(c):
        return np.stack([expand((c >> 11) & 31, 5), expand((c >> 5) & 63, 6), expand(c & 31, 5)], 1)

    a, b = rgb(c0), rgb(c1)
    four = (c0 > c1) | (fmt == 0x42)
    pal = np.zeros((len(blk), 4, 4), np.int64)
    pal[:, 0, :3], pal[:, 1, :3] = a, b
    pal[:, :, 3] = 255
    p2 = np.where(four[:, None], (2 * a + b + 1) // 3, (a + b + 1) // 2)
    p3 = np.where(four[:, None], (a + 2 * b + 1) // 3, 0)
    pal[:, 2, :3], pal[:, 3, :3] = p2, p3
    pal[:, 3, 3] = np.where(four, 255, 0)
    codes = (idx[:, None] >> (2 * np.arange(16))) & 3
    out = np.take_along_axis(pal, codes[:, :, None].repeat(4, 2), 1)
    if fmt == 0x42:
        a0, a1 = blk[:, 0], blk[:, 1]
        bits = sum(blk[:, 2 + i] << (8 * i) for i in range(6))
        k = np.arange(8)
        eight = np.where(k[None, :] == 0, a0[:, None], np.where(k[None, :] == 1, a1[:, None],
                         ((8 - k[None, :]) * a0[:, None] + (k[None, :] - 1) * a1[:, None] + 3) // 7))
        six = np.where(k[None, :] == 0, a0[:, None], np.where(k[None, :] == 1, a1[:, None],
                       ((6 - k[None, :]) * a0[:, None] + (k[None, :] - 1) * a1[:, None] + 2) // 5))
        six[:, 6], six[:, 7] = 0, 255
        alphas = np.where((a0 > a1)[:, None], eight, six)
        acode = (bits[:, None] >> (3 * np.arange(16))) & 7
        out[:, :, 3] = np.take_along_axis(alphas, acode, 1)
    img = out.reshape(bh, bw, 4, 4, 4).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 4)
    return img[:h, :w].astype(np.uint8)


def reference(fmt, w, h, data, tmp):
    if fmt in (0x40, 0x42):
        return bc_spec(fmt, w, h, data)
    if fmt == 0x10:
        # D3D samples A8 as (0, 0, 0, a).
        a = np.frombuffer(data, np.uint8).reshape(h, w)
        return np.stack([a * 0, a * 0, a * 0, a], 2)
    if fmt == 0x09:
        rg = np.frombuffer(data, np.uint8).reshape(h, w, 2)
        z = np.zeros((h, w), np.uint8)
        return np.stack([rg[..., 0], rg[..., 1], z, z + 255], 2)
    if fmt == 0x22:
        v = np.frombuffer(data, '<f2').astype(np.float64).reshape(h, w, 4)
        return np.round(np.clip(np.nan_to_num(v), 0, 1) * 255).astype(np.uint8)
    path = os.path.join(tmp, 'ref.dds')
    open(path, 'wb').write(dds(fmt, w, h, data))
    return ffmpeg_rgba(path, w, h)


def png(path, img):
    h, w, _ = img.shape
    subprocess.run(
        ['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba',
         '-s', f'{w}x{h}', '-i', '-', path], input=img.tobytes(), check=True)


def main():
    root = sys.argv[1]
    sbs = next((a[6:] for a in sys.argv[2:] if a.startswith('--sbs=')), None)
    bad = 0
    total = {}
    with tempfile.TemporaryDirectory() as tmp:
        for raw in sorted(glob.glob(os.path.join(root, '*.raw'))):
            m = re.match(r'(.*)\.f(\d+)\.(\d+)x(\d+)\.raw$', raw)
            base, fmt, w, h = m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4))
            ours = np.frombuffer(open(base + '.ours.rgba', 'rb').read(), np.uint8).reshape(h, w, 4)
            if fmt == 0x0B:
                same = ours.tobytes() == open(raw, 'rb').read()
                print(f'{os.path.basename(base)} fmt 0x0b stored bytes kept: {same}')
                continue
            try:
                ref = reference(fmt, w, h, open(raw, 'rb').read(), tmp)
            except subprocess.CalledProcessError as e:
                print(f'{os.path.basename(base)} fmt 0x{fmt:02x}: ffmpeg failed: {e.stderr.decode().strip()[:120]}')
                bad += 1
                continue
            diff = np.abs(ours.astype(int) - ref.astype(int))
            n = int((diff.max(axis=2) > 0).sum())
            key = f'0x{fmt:02x}'
            t = total.setdefault(key, [0, 0, 0])
            t[0] += 1
            t[1] += w * h
            t[2] += n
            if fmt in (0x40, 0x42):
                # ffmpeg as a second opinion: it widens endpoints with its
                # own rounding, so it differs by a level or two.
                path = os.path.join(tmp, 'ref.dds')
                open(path, 'wb').write(dds(fmt, w, h, open(raw, 'rb').read()))
                ff = np.abs(ours.astype(int) - ffmpeg_rgba(path, w, h).astype(int)).max()
                t.append(int(ff))
            if n:
                bad += 1
                print(f'{os.path.basename(base)} fmt {key} {w}x{h}: {n} texels differ, max {diff.max()}')
            if sbs and base.endswith('.m0'):
                scale = max(1, 256 // max(w, h))
                d = np.clip(diff * 8, 0, 255).astype(np.uint8)
                d[..., 3] = 255
                row = np.concatenate([ours, ref, d], axis=1)
                row = row.repeat(scale, 0).repeat(scale, 1)
                png(os.path.join(sbs, os.path.basename(base) + '.sbs.png'), row)
    for k, v in sorted(total.items()):
        levels, texels, n = v[:3]
        extra = f'; ffmpeg differs by at most {max(v[3:])} levels' if len(v) > 3 else ''
        print(f'format {k}: {levels} levels, {texels} texels, {n} differ from the reference{extra}')
    print('levels with differences:', bad)


main()
