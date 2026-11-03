"""Reads align.sh's captures: for each run (e: the sun's Enlighten Intensity
set to 0; h: the trees hidden), each frame against the frame before and
against the last frame before the change (the Lua ran after frame F, given
as the first argument): the share of pixels whose largest channel change is
over 8 levels. Needs Pillow.
Run: python3 -I align.py <F> <capture dir with e/ and h/>"""
import sys
from PIL import Image, ImageChops


def changed(a, b):
    d = ImageChops.difference(a.convert('RGB'), b.convert('RGB'))
    hist = [max(px) for px in d.getdata()]
    return sum(1 for v in hist if v > 8) / len(hist)


def main(argv):
    f, root = int(argv[1]), argv[2]
    for run in ('e', 'h'):
        frames = {}
        for n in range(f - 2, f + 5):
            try:
                frames[n] = Image.open('%s/%s/f%06d.png' % (root, run, n))
            except FileNotFoundError:
                pass
        base = frames[f]
        for n in sorted(frames):
            if n <= f - 2:
                continue
            prev = frames.get(n - 1)
            print('%s f%d: %.4f of pixels changed from f%d, %.4f from f%d (before the change)' % (
                run, n, changed(frames[n], prev) if prev else -1, n - 1, changed(frames[n], base), f))


main(sys.argv)
