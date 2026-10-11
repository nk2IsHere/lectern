"""Width of a coloured outline band in a footage frame, from a colour mask and its Euclidean distance
transform: width ~= 2 x (EDT value on the band's medial ridge) - 1 px-centre correction... reported as
the median over ridge pixels of (2*d - 1), d = EDT in px (pixel centres; a 1-px band gives d = 1).
The mask is the 50 % level between the line colour and the local background, so its width ~= FWHM.
Colours (classified in RGB from the decoder's yuv->rgb24 at the source resolution):
  white : min(R,G,B) > T and max-min < 60          (T default 150)
  yellow: R > T and G > T and B < 255 - T           (T default 150)
  red   : R - max(G,B) > T                           (T default 70)
  black : max(R,G,B) < T (only meaningful against a known brighter background) (T default 25)
Usage: outline_mask_width.py clip t x y w h colour [--thr T] [--level L] [--dump out.png]
       (x y w h = crop in source pixels; widths are also reported 1080p-equivalent = x 1080/source height;
        --level = line score level for the integral estimate, default p90 of the score on the ridge)"""
import argparse, subprocess, sys, statistics
import numpy as np
ap = argparse.ArgumentParser()
ap.add_argument('clip'); ap.add_argument('t', type=float)
for k in ('x', 'y', 'w', 'h'): ap.add_argument(k, type=int)
ap.add_argument('colour'); ap.add_argument('--thr', type=float); ap.add_argument('--dump'); ap.add_argument('--level', type=float)
a = ap.parse_args()
H0 = int(subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=height', '-of', 'csv=p=0',
                         a.clip], capture_output=True, text=True, check=True).stdout.strip())
raw = subprocess.run(['ffmpeg', '-v', 'error', '-ss', '%.3f' % a.t, '-i', a.clip, '-frames:v', '1', '-vf',
                      'crop=%d:%d:%d:%d' % (a.w, a.h, a.x, a.y), '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'],
                     capture_output=True, check=True).stdout
img = np.frombuffer(raw, np.uint8).reshape(a.h, a.w, 3).astype(np.int32)
R, G, B = img[..., 0], img[..., 1], img[..., 2]
mx, mn = img.max(-1), img.min(-1)
c = a.colour
if c == 'white': T = a.thr or 150; m = (mn > T) & (mx - mn < 60)
elif c == 'yellow': T = a.thr or 150; m = (R > T) & (G > T) & (B < 255 - T)
elif c == 'red': T = a.thr or 70; m = (R - np.maximum(G, B)) > T
elif c == 'black': T = a.thr or 25; m = mx < T
else: sys.exit('colour?')
def edt(mask):
    INF = 1e9
    f = np.where(mask, INF, 0.0)
    def edt1d(fv):
        n = len(fv); d = np.zeros(n); v = np.zeros(n, int); z = np.zeros(n + 1); k = 0; v[0] = 0; z[0] = -INF; z[1] = INF
        for q in range(1, n):
            s = ((fv[q] + q * q) - (fv[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k])
            while s <= z[k]:
                k -= 1; s = ((fv[q] + q * q) - (fv[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k])
            k += 1; v[k] = q; z[k] = s; z[k + 1] = INF
        k = 0
        for q in range(n):
            while z[k + 1] < q: k += 1
            d[q] = (q - v[k]) ** 2 + fv[v[k]]
        return d
    g = np.array([edt1d(col) for col in f.T]).T
    return np.sqrt(np.array([edt1d(row) for row in g]))
d = edt(m)
# medial ridge: pixels whose d is >= all 8 neighbours and > 0
pad = np.pad(d, 1)
nb = np.stack([pad[1 + dy:1 + dy + a.h, 1 + dx:1 + dx + a.w] for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx])
ridge = m & (d >= nb.max(0)) & (d > 0)
vals = 2 * d[ridge] - 1
s = 1080.0 / H0
if len(vals) == 0: sys.exit('no ridge pixels (mask empty?)')
q = np.percentile(vals, [25, 50, 75])
print('%s t=%.3f crop=%dx%d+%d+%d colour=%s T=%g mask px=%d ridge px=%d' % (a.clip.split('/')[-1], a.t, a.w, a.h, a.x, a.y, c, T, m.sum(), ridge.sum()))
print('band width (2d-1), source px: p25=%.2f median=%.2f p75=%.2f  ->  1080p-equivalent: p25=%.2f median=%.2f p75=%.2f' % (
    q[0], q[1], q[2], q[0] * s, q[1] * s, q[2] * s))
print('area/half-perimeter estimate (source px): %.2f' % (m.sum() / max(1, (np.abs(np.diff(m.astype(int), axis=0)).sum() + np.abs(np.diff(m.astype(int), axis=1)).sum()) / 2 / 1.27)))
# Profile-integral estimate: at every 4th ridge pixel take the EDT gradient as the band normal, sample the
# colour score across the band (+-(d+7) px, 0.25 px steps, bilinear), subtract a linear baseline between the
# two outer 2-px windows and divide the integral by (line level - baseline). Linear blur (scaler, chroma
# subsampling, codec) preserves the integral, so this does not depend on the threshold.
if c == 'white': S = mn.astype(float)
elif c == 'yellow': S = (np.minimum(R, G) - B).astype(float)
elif c == 'red': S = (R - np.maximum(G, B)).astype(float)
else: S = (255 - mx).astype(float)
level = np.percentile(S[ridge], 90) if a.level is None else a.level
gy, gx = np.gradient(d)
def bil(img2, x, y):
    x = min(max(x, 0), a.w - 1.001); y = min(max(y, 0), a.h - 1.001)
    i, j = int(x), int(y); fx, fy = x - i, y - j
    return img2[j, i] * (1 - fx) * (1 - fy) + img2[j, i + 1] * fx * (1 - fy) + img2[j + 1, i] * (1 - fx) * fy + img2[j + 1, i + 1] * fx * fy
ws = []
ys_, xs_ = np.nonzero(ridge)
for yy, xx in list(zip(ys_, xs_))[::4]:
    n = np.array([gx[yy, xx], gy[yy, xx]])
    # on the ridge the gradient vanishes: use the gradient one pixel off the ridge via a structure estimate
    win = d[max(yy - 2, 0):yy + 3, max(xx - 2, 0):xx + 3]
    wy, wx = np.gradient(win) if min(win.shape) > 1 else (np.zeros(1), np.zeros(1))
    J = np.array([[np.sum(wx * wx), np.sum(wx * wy)], [np.sum(wx * wy), np.sum(wy * wy)]])
    ev, evec = np.linalg.eigh(J)
    n = evec[:, 1]
    if ev[1] <= 1e-6: continue
    half = d[yy, xx] + 7
    ts = np.arange(-half, half + 1e-6, 0.25)
    prof = np.array([bil(S, xx + t * n[0], yy + t * n[1]) for t in ts])
    k = int(2 / 0.25)
    b0, b1 = prof[:k].mean(), prof[-k:].mean()
    base = b0 + (b1 - b0) * (ts - ts[0]) / (ts[-1] - ts[0])
    lvl = level - (b0 + b1) / 2
    if lvl <= 0: continue
    ws.append(np.sum(prof - base) * 0.25 / lvl)
if ws:
    q2 = np.percentile(ws, [25, 50, 75])
    print('profile-integral width (line level %.0f), source px: p25=%.2f median=%.2f p75=%.2f (n=%d) -> 1080p-eq median=%.2f' % (
        level, q2[0], q2[1], q2[2], len(ws), q2[1] * s))
if a.dump:
    out = img.copy().astype(np.uint8); out[m] = [255, 0, 255]; out[ridge] = [0, 255, 0]
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', '%dx%d' % (a.w, a.h), '-i', '-', a.dump],
                   input=out.tobytes(), check=True)
