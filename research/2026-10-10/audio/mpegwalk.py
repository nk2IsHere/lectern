"""Walk MPEG audio frames inside an FSB5 (codec 11) sample; report frame
sizes, padding bytes between frames, and optionally write a raw .mp3 with the
inter-frame padding removed. Usage: python3 -I mpegwalk.py <fsb> [out.mp3]
"""
import sys
import os
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fsb5  # noqa: E402

BR = {  # (version_bits, layer_bits) -> table in kbps
    (3, 1): [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],  # MPEG1 L3
    (2, 1): [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],      # MPEG2 L3
    (0, 1): [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],      # MPEG2.5 L3
    (3, 2): [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],  # MPEG1 L2
}
SR = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}


def frame_info(b):
    if len(b) < 4 or b[0] != 0xFF or (b[1] & 0xE0) != 0xE0:
        return None
    ver = (b[1] >> 3) & 3
    layer = (b[1] >> 1) & 3
    bri = b[2] >> 4
    sri = (b[2] >> 2) & 3
    pad = (b[2] >> 1) & 1
    mode = b[3] >> 6
    br = BR[(ver, layer)][bri] * 1000
    sr = SR[ver][sri]
    if layer == 1:  # L3
        spf = 1152 if ver == 3 else 576
    else:
        spf = 1152
    size = spf // 8 * br // sr + pad
    return dict(ver=ver, layer=4 - layer, br=br, sr=sr, pad=pad, mode=mode, size=size, spf=spf)


def main():
    fn = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else None
    with open(fn, 'rb') as f:
        info = fsb5.parse(f, 0)
        s = info['samples'][0]
        f.seek(s['abs_offset'])
        data = f.read(s['stream_size'])
    p = 0
    frames = []
    gaps = Counter()
    raw = bytearray()
    while p + 4 <= len(data):
        fi = frame_info(data[p:p+4])
        if not fi:
            # skip padding (zeros) until next sync
            q = p
            while q < len(data) and data[q] == 0:
                q += 1
            gaps[q - p] += 1
            if q == p or q >= len(data):
                break
            p = q
            continue
        if p + fi['size'] > len(data):
            print('truncated trailing frame header at', p, 'need', fi['size'], 'have', len(data) - p)
            break
        frames.append(fi)
        raw += data[p:p + fi['size']]
        p += fi['size']
    print('frames', len(frames), 'bytes parsed', p, 'of', len(data))
    print('frame header kinds', Counter((f['ver'], f['layer'], f['br'], f['sr'], f['mode']) for f in frames))
    print('frame sizes', Counter(f['size'] for f in frames).most_common(5))
    print('padding-bit set', sum(f['pad'] for f in frames))
    print('zero-gap lengths between frames', dict(gaps))
    print('frames*spf', len(frames) * frames[0]['spf'], 'header num_samples', s['num_samples'])
    if out:
        with open(out, 'wb') as o:
            o.write(raw)
        print('wrote', out, len(raw))


if __name__ == '__main__':
    main()
