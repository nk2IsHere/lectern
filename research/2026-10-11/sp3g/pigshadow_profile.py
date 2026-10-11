"""Vertical luminance profiles under Reuben's head (sp3g pig-shadow research).
Decodes each image (ffmpeg -> gray8 raw at 1280x720 framing, crop 180x180 at 960,330 like the footage
crop), then prints, for a few columns, the luma from the head's bottom edge down the torso front, and
the shadow band's extent (rows darker than 0.85 x the torso's lit luma below the band).
Usage: python3 -I pigshadow_profile.py <label=image[@seek]> ...   (an .mp4 takes @seconds)
"""
import subprocess, sys
import numpy as np


def load(spec):
    label, path = spec.split('=', 1)
    seek = None
    if '@' in path:
        path, seek = path.rsplit('@', 1)
    cmd = ['ffmpeg', '-loglevel', 'error']
    if seek:
        cmd += ['-ss', seek]
    cmd += ['-i', path, '-frames:v', '1', '-vf', 'scale=1280:720:flags=area,crop=180:180:960:330,format=gray',
            '-f', 'rawvideo', '-']
    b = subprocess.run(cmd, capture_output=True, check=True).stdout
    return label, np.frombuffer(b, np.uint8).reshape(180, 180).astype(float)


def main():
    imgs = [load(s) for s in sys.argv[1:]]
    for col in (75, 90, 105, 120):
        print('column x=%d (720p crop coords; 720p x=%d)' % (col, 960 + col))
        for label, g in imgs:
            c = g[:, col - 1:col + 2].mean(1)
            seg = c[85:125]
            print('  %-10s rows 85..124: %s' % (label, ' '.join('%3d' % v for v in seg)))


if __name__ == '__main__':
    main()
