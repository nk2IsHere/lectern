"""sheet.py (rest/sheet.py with the exe's letterbox cut: the S2 harness's back buffer is
1280x800 with the 16:9 picture in rows 39-758; the port's capture is the picture alone)
sheet.py <align.txt> <exe frame dir> <port capture dir> <out prefix> [--per=12]
[--w=400]: contact sheets of exe | port pairs for a quick scan, from
walk/align.py's lines (exe file, port time, anchor, meta) and the player's
capture (frame_<t>.png, t to two decimals as --at gave it). Each pair is
labelled with the exe frame and the port time and gets its mean absolute
difference; <out prefix>_<n>.png per --per pairs, and <out prefix>.txt lists
every pair's difference, largest first. Needs anaconda's python (PIL,
numpy). Frames are game-derived: outputs stay off-repo."""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--'))
align, exe_dir, port_dir, out = args
per = int(opts.get('per', 12))
w = int(opts.get('w', 400))
pairs = []
for line in open(align):
    p = line.split()
    if len(p) < 2 or p[1] == 'none':
        continue
    port = os.path.join(port_dir, 'frame_%.2f.png' % float(p[1]))
    if not os.path.exists(port):
        continue
    pairs.append((p[0], float(p[1]), os.path.join(exe_dir, p[0]), port))
rows = []
for name, t, e, q in pairs:
    a = Image.open(e).convert('RGB')
    if a.size == (1280, 800):
        a = a.crop((0, 39, 1280, 759))
    b = Image.open(q).convert('RGB').resize(a.size, Image.BILINEAR)
    d = np.abs(np.asarray(a).astype(np.int16) - np.asarray(b).astype(np.int16)).mean()
    h = a.size[1] * w // a.size[0]
    rows.append((name, t, d, a.resize((w, h)), b.resize((w, h))))
with open(out + '.txt', 'w') as f:
    for name, t, d, _, _ in sorted(rows, key=lambda r: -r[2]):
        f.write('%s %.2f %.1f\n' % (name, t, d))
for n in range(0, len(rows), per):
    chunk = rows[n:n + per]
    h = chunk[0][3].size[1]
    cols = 2
    sheet = Image.new('RGB', (cols * (2 * w + 12), ((len(chunk) + 1) // 2) * (h + 18)), (40, 40, 40))
    dr = ImageDraw.Draw(sheet)
    for i, (name, t, d, a, b) in enumerate(chunk):
        x = (i % cols) * (2 * w + 12)
        y = (i // cols) * (h + 18)
        sheet.paste(a, (x, y + 16))
        sheet.paste(b, (x + w + 4, y + 16))
        dr.text((x + 2, y + 2), '%s | port %.2f s | d %.1f' % (name, t, d), fill=(255, 255, 0))
    sheet.save('%s_%02d.png' % (out, n // per))
print('%d pairs' % len(rows))
