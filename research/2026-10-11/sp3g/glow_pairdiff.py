"""Compare a footage frame with our capture frame (1280x720) around a point: prints both RGB along a row and a
column through (x,y) (in 1280x720 coordinates) and the footage-minus-ours difference.
Usage: glow_pairdiff.py <video> <footage t> <our png> <x> <y> <half-width>"""
import subprocess, sys
import numpy as np
vid, t, png, X, Y, R = sys.argv[1], float(sys.argv[2]), sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
def grab(args, W=1280, H=720):
    raw = subprocess.run(['ffmpeg', '-loglevel', 'error'] + args + ['-vf', 'scale=%d:%d:flags=area' % (W, H), '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8)[:W * H * 3].reshape(H, W, 3).astype(int)
F = grab(['-ss', str(t), '-i', vid]); O = grab(['-i', png])
print('# row y=%d' % Y)
for x in range(X - R, X + R + 1): print('x=%4d foot %s ours %s diff %s' % (x, F[Y, x], O[Y, x], F[Y, x] - O[Y, x]))
print('# col x=%d' % X)
for y in range(Y - R, Y + R + 1): print('y=%4d foot %s ours %s diff %s' % (y, F[y, X], O[y, X], F[y, X] - O[y, X]))
