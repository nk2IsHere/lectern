"""sbs.py <out.png> <exe.png> <port.png> [<third.png>] [--crop=x,y,w,h] [--zoom=n]:
writes the pictures side by side (exe | port [| fix]) at the exe's size,
optionally cropped to a region and zoomed, and prints the mean absolute
difference per channel between the first two. Needs anaconda's python
(numpy, PIL). Frames are game-derived: outputs stay off-repo."""
import sys

import numpy as np
from PIL import Image

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--'))
out, paths = args[0], args[1:]
ims = [Image.open(p).convert('RGB') for p in paths]
size = ims[0].size
ims = [im if im.size == size else im.resize(size, Image.BILINEAR) for im in ims]
if 'crop' in opts:
    x, y, w, h = map(int, opts['crop'].split(','))
    ims = [im.crop((x, y, x + w, y + h)) for im in ims]
z = int(opts.get('zoom', 1))
if z > 1:
    ims = [im.resize((im.size[0] * z, im.size[1] * z), Image.NEAREST) for im in ims]
w, h = ims[0].size
sheet = Image.new('RGB', (w * len(ims) + 8 * (len(ims) - 1), h), (255, 0, 255))
for i, im in enumerate(ims):
    sheet.paste(im, (i * (w + 8), 0))
sheet.save(out)
a = np.asarray(ims[0]).astype(np.int16)
b = np.asarray(ims[1]).astype(np.int16)
print('%s mean |d| %s' % (out, np.abs(a - b).mean(axis=(0, 1)).round(2)))
