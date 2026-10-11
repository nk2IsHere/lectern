"""Stricter sun finder: bright yellow-white blobs (R>=250, G>=235, 40<=B<=235) whose 3-px surrounding ring is
mostly sky-like (B >= R-10 and B >= 150). Prints time, blob size and centre at the scan size.
Usage: glow_sunscan2.py <video> [fps=2] [w=480] [t0] [t1]"""
import subprocess, sys
import numpy as np
vid = sys.argv[1]; fps = float(sys.argv[2]) if len(sys.argv) > 2 else 2.0; W = int(sys.argv[3]) if len(sys.argv) > 3 else 480
t0 = float(sys.argv[4]) if len(sys.argv) > 4 else 0; t1 = float(sys.argv[5]) if len(sys.argv) > 5 else 1e9
H = W * 9 // 16
p = subprocess.Popen(['ffmpeg', '-loglevel', 'error', '-ss', str(t0), '-t', str(t1 - t0), '-i', vid, '-vf',
                      'fps=%g,scale=%d:%d:flags=area' % (fps, W, H), '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], stdout=subprocess.PIPE)
def label(m):
    lab = np.zeros(m.shape, int); n = 0
    for y, x in zip(*np.nonzero(m)):
        if lab[y, x]: continue
        n += 1; st = [(y, x)]; lab[y, x] = n
        while st:
            cy, cx = st.pop()
            for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                yy, xx = cy + dy, cx + dx
                if 0 <= yy < m.shape[0] and 0 <= xx < m.shape[1] and m[yy, xx] and not lab[yy, xx]:
                    lab[yy, xx] = n; st.append((yy, xx))
    return lab, n
k = 0
while True:
    b = p.stdout.read(W * H * 3)
    if len(b) < W * H * 3: break
    a = np.frombuffer(b, np.uint8).reshape(H, W, 3).astype(int)
    r, g, bl = a[..., 0], a[..., 1], a[..., 2]
    m = (r >= 250) & (g >= 235) & (bl >= 40) & (bl <= 235)
    sky = (bl >= r - 10) & (bl >= 150)
    if m.sum() >= 2:
        lab, n = label(m)
        for i in range(1, n + 1):
            ys, xs = np.nonzero(lab == i)
            if len(ys) < 2 or len(ys) > 2000: continue
            y0, y1, x0, x1 = max(ys.min() - 4, 0), min(ys.max() + 5, H), max(xs.min() - 4, 0), min(xs.max() + 5, W)
            box = np.zeros((H, W), bool); box[y0:y1, x0:x1] = True
            ring = box & ~(lab == i)
            frac = sky[ring].mean() if ring.any() else 0
            if frac >= 0.4:
                print('t=%.2f size=%d centre=(%.1f,%.1f) bbox=%dx%d skyring=%.2f' % (t0 + k / fps, len(ys), xs.mean(), ys.mean(), xs.max() - xs.min() + 1, ys.max() - ys.min() + 1, frac))
    k += 1
