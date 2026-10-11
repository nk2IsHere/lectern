"""Measure the width (px at the frame's resolution) of a coloured outline band along a silhouette edge in
a footage frame, from the decoder's native yuv420p planes (no RGB round trip).
Method: for K stations along the edge segment P0->P1 it samples a profile along the outward normal
(t > 0 = background side) with bilinear interpolation at 0.25 px, on luma Y (full res) and Cr (half res,
upsampled bilinearly here). Width estimates per station:
  - FWHM of the Cr excess over the local baseline (the line is red/yellow, background/object are not);
  - integral width: integral(Cr - baseline) / (CrLine - baseline), baseline = linear between the two
    flat windows; CrLine is passed in (pure line colour, e.g. 240 for (1,0,0) BT.709 limited range) or
    taken as the max over all stations (--crline auto). Chroma subsampling and linear blur preserve
    the integral, so this is the robust estimate for thin lines.
  For a yellow line use --chan cb (yellow has low Cb): the excess is baseline - Cb.
Usage: outline_width.py clip.mp4 t_seconds x0 y0 x1 y1 nx ny [--k 12] [--half 10] [--crline N|auto]
       [--chan cr|cb] [--dump out.png]"""
import argparse, math, statistics, subprocess, sys
ap = argparse.ArgumentParser()
ap.add_argument('clip'); ap.add_argument('t', type=float)
for a in ('x0', 'y0', 'x1', 'y1', 'nx', 'ny'): ap.add_argument(a, type=float)
ap.add_argument('--k', type=int, default=12); ap.add_argument('--half', type=float, default=10)
ap.add_argument('--crline', default='auto'); ap.add_argument('--chan', default='cr')
a = ap.parse_args()
W, H = map(int, subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height',
                                '-of', 'csv=p=0', a.clip], capture_output=True, text=True, check=True).stdout.strip().split(','))
raw = subprocess.run(['ffmpeg', '-v', 'error', '-ss', '%.3f' % a.t, '-i', a.clip, '-frames:v', '1', '-f', 'rawvideo',
                      '-pix_fmt', 'yuv420p', '-'], capture_output=True, check=True).stdout
Y = raw[:W * H]; Cb = raw[W * H:W * H + W * H // 4]; Cr = raw[W * H + W * H // 4:]
def bil(plane, w, h, x, y):
    x = min(max(x, 0), w - 1.001); y = min(max(y, 0), h - 1.001)
    i, j = int(x), int(y); fx, fy = x - i, y - j
    g = lambda u, v: plane[v * w + u]
    return (g(i, j) * (1 - fx) * (1 - fy) + g(i + 1, j) * fx * (1 - fy) + g(i, j + 1) * (1 - fx) * fy + g(i + 1, j + 1) * fx * fy)
def ys(x, y): return bil(Y, W, H, x, y)
def cs(x, y):  # chroma sample positions: MPEG-2/H.264 left-sited horizontally, centred vertically
    p = Cr if a.chan == 'cr' else Cb
    v = bil(p, W // 2, H // 2, x / 2.0, (y - 0.5) / 2.0)
    return v if a.chan == 'cr' else 255 - v
nl = math.hypot(a.nx, a.ny); nx, ny = a.nx / nl, a.ny / nl
step = 0.25; ts = [i * step for i in range(int(-a.half / step), int(a.half / step) + 1)]
profiles = []
for k in range(a.k):
    s = (k + 0.5) / a.k
    px, py = a.x0 + (a.x1 - a.x0) * s, a.y0 + (a.y1 - a.y0) * s
    profiles.append((px, py, [cs(px + t * nx, py + t * ny) for t in ts], [ys(px + t * nx, py + t * ny) for t in ts]))
peak_all = max(max(c) for _, _, c, _ in profiles)
crline = peak_all if a.crline == 'auto' else float(a.crline)
fw, iw = [], []
print('frame %dx%d t=%.3f chan=%s line level=%.1f (%s)' % (W, H, a.t, a.chan, crline, a.crline))
for px, py, c, yv in profiles:
    n = len(ts); win = int(2.5 / step)
    bin_ = statistics.median(c[:win]); bout = statistics.median(c[-win:])
    base = [bin_ + (bout - bin_) * i / (n - 1) for i in range(n)]
    ex = [c[i] - base[i] for i in range(n)]
    pk = max(ex); ip = ex.index(pk)
    lo = ip
    while lo > 0 and ex[lo] > pk / 2: lo -= 1
    hi = ip
    while hi < n - 1 and ex[hi] > pk / 2: hi += 1
    fwhm = (hi - lo) * step
    lvl = crline - (bin_ + bout) / 2
    integ = sum(e for e in ex[win:n - win]) * step / lvl if lvl > 0 else float('nan')
    fw.append(fwhm); iw.append(integ)
    print('  (%6.1f,%6.1f) base in/out=%5.1f/%5.1f peak=%+5.1f @t=%+5.2f  FWHM=%4.2f  integral width=%4.2f  Y: in=%5.1f min=%5.1f out=%5.1f' % (
        px, py, bin_, bout, pk, ts[ip], fwhm, integ, statistics.median(yv[:win]), min(yv), statistics.median(yv[-win:])))
print('median FWHM=%.2f px  median integral width=%.2f px  (stations=%d)' % (statistics.median(fw), statistics.median(iw), len(fw)))
