"""Measure whether a dark outline band sits on a silhouette edge in a footage frame.
For each scanline y in [y0, y1) it finds the edge between background (bg side) and object (obj side)
along x inside [x0, x1) as the first crossing of the 50% level between the background median
(far bg window) and the object median (far object window), then reports the darkest luma in the
band [edge - 6 px, edge + 2 px] relative to the background luma. A black line of width w px,
blurred by the capture's ~2-4 px edge ramp, must pull the band below the background
(dip > 0); a plain AA/compression ramp stays between bg and object (dip <= ~0).
Luma = 0.299R + 0.587G + 0.114B on the 8-bit frame. Prints per-row results and a summary.
Usage: edgeprofile.py frame.png x0 x1 y0 y1 bgside(left|right) [step]"""
import struct, subprocess, sys, statistics
png, x0, x1, y0, y1, side = sys.argv[1], *map(int, sys.argv[2:6]), sys.argv[6]
step = int(sys.argv[7]) if len(sys.argv) > 7 else 10
probe = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'stream=width,height', '-of', 'csv=p=0', png],
                       capture_output=True, text=True, check=True).stdout.strip().split(',')
W, H = int(probe[0]), int(probe[1])
raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', png, '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'],
                     capture_output=True, check=True).stdout
def luma(x, y):
    o = 3 * (y * W + x); r, g, b = raw[o], raw[o + 1], raw[o + 2]
    return 0.299 * r + 0.587 * g + 0.114 * b
dips, rows = [], 0
for y in range(y0, y1, step):
    xs = list(range(x0, x1)) if side == 'left' else list(range(x1 - 1, x0 - 1, -1))
    L = [luma(x, y) for x in xs]
    bg = statistics.median(L[:12]); ob = statistics.median(L[-12:])
    mid = (bg + ob) / 2
    k = next((i for i, v in enumerate(L) if (v - mid) * (ob - bg) > 0), None)
    if k is None or abs(ob - bg) < 20: continue
    band = L[max(k - 6, 0):k + 3]
    darkest = min(band)
    dip = bg - darkest          # > 0: something darker than the background sits on the edge
    rows += 1; dips.append(dip)
    print('y=%4d edge x=%4d bg=%6.1f obj=%6.1f darkest=%6.1f dip=%+6.1f ramp=%s' % (
        y, xs[k], bg, ob, darkest, dip, ' '.join('%.0f' % v for v in L[max(k - 6, 0):k + 4])))
if rows:
    print('rows=%d  dip max=%+.1f  median=%+.1f' % (rows, max(dips), statistics.median(dips)))
