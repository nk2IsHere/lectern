"""Scan a footage video for sun-coloured blobs (MCSM obj_sunA texel colours ~(255,215,74)/(255,242,167)/
(255,255,214)) to find shots with the sun in view. Prints time, pixel count and bbox at the scan size.
Usage: glow_sunscan.py <video> [fps=2] [w=320]"""
import subprocess, sys
import numpy as np
vid = sys.argv[1]; fps = float(sys.argv[2]) if len(sys.argv) > 2 else 2.0; W = int(sys.argv[3]) if len(sys.argv) > 3 else 320
H = W * 9 // 16
p = subprocess.Popen(['ffmpeg', '-loglevel', 'error', '-i', vid, '-vf', 'fps=%g,scale=%d:%d:flags=area' % (fps, W, H),
                      '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], stdout=subprocess.PIPE)
k = 0
while True:
    b = p.stdout.read(W * H * 3)
    if len(b) < W * H * 3: break
    a = np.frombuffer(b, np.uint8).reshape(H, W, 3).astype(int)
    r, g, bl = a[..., 0], a[..., 1], a[..., 2]
    m = (r >= 235) & (g >= 195) & (bl <= 225) & (r - bl >= 30) & (g - bl >= 20)
    n = int(m.sum())
    if n >= 3:
        ys, xs = np.nonzero(m)
        print('t=%7.2f n=%4d bbox x[%d,%d] y[%d,%d]' % (k / fps, n, xs.min(), xs.max(), ys.min(), ys.max()))
    k += 1
