"""sbs.py <out.png> <exe.png> <port.png> [label]: exe | port side by side at 1280x720 each, halved."""
import sys
from PIL import Image, ImageDraw
o, a, b = sys.argv[1:4]
A = Image.open(a).convert('RGB').resize((640, 360)); B = Image.open(b).convert('RGB').resize((640, 360))
im = Image.new('RGB', (1280, 380), 'black'); im.paste(A, (0, 20)); im.paste(B, (640, 20))
d = ImageDraw.Draw(im); d.text((4, 4), 'exe ' + a.split('/')[-1], fill='white'); d.text((644, 4), 'port ' + b.split('/')[-1] + ' ' + (sys.argv[4] if len(sys.argv) > 4 else ''), fill='white')
im.save(o)
