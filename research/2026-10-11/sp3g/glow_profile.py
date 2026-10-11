"""Print RGB values along a row or column of a video frame (ffmpeg-decoded, full res).
Usage: glow_profile.py <video> <t> row <y> <x0> <x1> | col <x> <y0> <y1>   [--avg N: average N frames from t at 1/60 s]"""
import subprocess, sys
import numpy as np
vid, t, mode = sys.argv[1], float(sys.argv[2]), sys.argv[3]
a, b, c = int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
navg = int(sys.argv[sys.argv.index('--avg') + 1]) if '--avg' in sys.argv else 1
raw = subprocess.run(['ffmpeg', '-loglevel', 'error', '-ss', str(t), '-i', vid, '-frames:v', str(navg), '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'],
                     capture_output=True).stdout
W, H = 1920, 1080
fr = np.frombuffer(raw, np.uint8)[: navg * W * H * 3].reshape(navg, H, W, 3).astype(float).mean(0)
if mode == 'row':
    for x in range(b, c): print(x, ' '.join('%5.1f' % v for v in fr[a, x]))
else:
    for y in range(b, c): print(y, ' '.join('%5.1f' % v for v in fr[y, a]))
