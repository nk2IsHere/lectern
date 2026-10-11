#!/usr/bin/env python3
"""Project Telltale-frame points through a chore camera key and mark them on a frame
(SP3f blocking-movers: checks the predicted Mover positions against footage).

Conventions (REPORT-camera-fov: vFOV = 0.75 * FoV, aspect 16:9): view = conj(q) * (p - c),
+Z forward, +Y up, and view +X maps to screen LEFT (checked on footage: the armour stand and
Jesse land on their footage pixels only this way; the data frame is right-handed).
Usage: blockproj.py <frame.png> <out.png> "<qx,qy,qz,qw>" "<cx,cy,cz>" <vfov_deg> name=x,y,z[,h] ...
  h (optional): also project the point h metres above (a standing character's head).
Prints pixel coordinates; draws crosses (needs PIL: run with the anaconda python).
"""
import math
import sys


def qrot(q, v):
    x, y, z, w = q
    tx, ty, tz = 2 * (y * v[2] - z * v[1]), 2 * (z * v[0] - x * v[2]), 2 * (x * v[1] - y * v[0])
    return (v[0] + w * tx + (y * tz - z * ty), v[1] + w * ty + (z * tx - x * tz), v[2] + w * tz + (x * ty - y * tx))


def project(q, c, vfov, p, W, H):
    qi = (-q[0], -q[1], -q[2], q[3])
    v = qrot(qi, tuple(a - b for a, b in zip(p, c)))
    if v[2] <= 0:
        return None
    tv = math.tan(math.radians(vfov) / 2)
    th = tv * W / H
    return (W / 2 - v[0] / v[2] / th * W / 2, H / 2 - v[1] / v[2] / tv * H / 2, v[2])


def main():
    frame, out, qs, cs, vfov = sys.argv[1:6]
    q = tuple(float(x) for x in qs.split(','))
    c = tuple(float(x) for x in cs.split(','))
    vfov = float(vfov)
    try:
        from PIL import Image, ImageDraw
        im = Image.open(frame).convert('RGB')
        W, H = im.size
        dr = ImageDraw.Draw(im)
    except ImportError:
        im, W, H, dr = None, 1920, 1080, None
    for arg in sys.argv[6:]:
        name, xyz = arg.split('=')
        vals = [float(x) for x in xyz.split(',')]
        p = tuple(vals[:3])
        pts = [('feet', p)]
        if len(vals) > 3:
            pts.append(('top', (p[0], p[1] + vals[3], p[2])))
        for lab, pp in pts:
            r = project(q, c, vfov, pp, W, H)
            if r is None:
                print('%s %s behind camera' % (name, lab))
                continue
            print('%-10s %-4s px (%.0f, %.0f) depth %.2f m  [frame %dx%d]' % (name, lab, r[0], r[1], r[2], W, H))
            if dr:
                x, y = r[0], r[1]
                dr.line([(x - 12, y), (x + 12, y)], fill=(255, 0, 255), width=3)
                dr.line([(x, y - 12), (x, y + 12)], fill=(255, 0, 255), width=3)
                dr.text((x + 8, y + 8), name + ' ' + lab, fill=(255, 0, 255))
    if im is not None:
        im.save(out)


main()
