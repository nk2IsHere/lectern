"""acceptance.py <exe acc dir> <ours capture dir> <out dir> [--start=<s>]: pairs each
S2d acceptance frame (look.sh's acc/, frames.jsonl) with our capture of the same chore time
(acceptance.sh: frame_<t>.png, t = 0.1333 - 0.0001 + meta) and writes exe | ours | diff side by
sides to <out>/sbs_<frame>.png, then registers each pair with the D1 method
(research/2026-10-11/sp3f/fov_register.py at 91fd781b: zoom s and translation about the centre,
s = 1 the same camera) and writes <out>/register.tsv. Masks the subtitle band (bottom 15 % of the
picture) on both sides for the registration. Needs anaconda's python (numpy, scipy, skimage, PIL).
Frames are game-derived: outputs stay off-repo."""
import json, os, re, subprocess, sys

import numpy as np
from PIL import Image

exe_dir, ours_dir, out = sys.argv[1:4]
opts = dict(a[2:].split('=', 1) for a in sys.argv[4:] if a.startswith('--'))
reg = opts.get('register', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fov_register.py'))
os.makedirs(out, exist_ok=True)
rows = []
first = None
for line in open(os.path.join(exe_dir, 'frames.jsonl')):
    f = json.loads(line)
    first = first or f
    # Past the chore's end the chore time carries on by frame number.
    t = float(opts.get('start', 0.1333333)) - 0.0001 + first['meta'][0] + (f['frame'] - first['frame']) * f['fixed_dt']
    ours = os.path.join(ours_dir, 'frame_%.2f.png' % t)
    exe = os.path.join(exe_dir, f['file'])
    if not os.path.exists(ours):
        print('%s: no capture at %.2f' % (f['file'], t))
        continue
    a = np.asarray(Image.open(exe).convert('RGB')).astype(np.int16)
    b = np.asarray(Image.open(ours).convert('RGB').resize((a.shape[1], a.shape[0]))).astype(np.int16)
    d = np.clip(np.abs(a - b).max(-1) * 4, 0, 255).astype(np.uint8)
    sbs = np.concatenate([a.astype(np.uint8), b.astype(np.uint8), np.repeat(d[..., None], 3, -1)], 1)
    Image.fromarray(sbs).save(os.path.join(out, 'sbs_%s' % f['file']))
    h, w = a.shape[:2]
    band = '0,%d,%d,%d' % (int(h * 0.85), w, h)
    r = subprocess.run([sys.executable, '-I', reg, exe, ours, '1', '--fmask', band, '--omask', band,
                        '--smin', '0.9', '--smax', '1.1'], capture_output=True, text=True)
    m = re.search(r'RESULT s=([\d.]+) NCC=([-\d.]+) t=\(([-+\d.]+),([-+\d.]+)\)', r.stdout)
    if m is None:
        print('%s: registration failed: %s' % (f['file'], (r.stderr or r.stdout)[-200:]))
        continue
    row = (f['file'], t, float(m[1]), float(m[2]), float(m[3]), float(m[4]), float(np.abs(a - b).mean()))
    rows.append(row)
    print('%s t=%.2f s=%.4f NCC=%.3f t=(%+.4f,%+.4f) mean|d|=%.2f' % row)
with open(os.path.join(out, 'register.tsv'), 'w') as fh:
    fh.write('frame\tt\ts\tncc\ttx\tty\tmeanabs\n')
    for row in rows:
        fh.write('%s\t%.4f\t%.4f\t%.4f\t%.4f\t%.4f\t%.2f\n' % row)
ok = sum(1 for r in rows if abs(r[2] - 1) <= 0.005)
print('%d of %d frames at s = 1.000 +- 0.005' % (ok, len(rows)))
