#!/usr/bin/env python3
"""The player's icon and the README's logo: a prismarine warrior's head from
the front, eyes glowing.

The committed icon is the warrior's real head, rendered here from an S2
slice of your own install (its head, brow and tentacle meshes from the
front, the tentacles under the chin as its beard, with its skin; the eyes
from the skin's glow mask). It is the one piece of game art git holds, the
owner's exception for the logo (docs/memory/rules.md):

    python3 apps/mcsm_player/tool/make_icon.py --slice=<slice>

writes the macOS icon set, the Windows .ico, the Linux window icon and
docs/logo.png (the head alone on nothing). Without --slice it draws a
stand-in pixel by pixel from no game asset. `--preview=<png>` and
`--logo=<png>` write one picture and nothing else.

Needs Pillow and numpy.
"""
import json
import os
import random
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
MAC = os.path.join(APP, 'macos/Runner/Assets.xcassets/AppIcon.appiconset')
WIN = os.path.join(APP, 'windows/runner/resources/app_icon.ico')
LINUX = os.path.join(APP, 'linux/runner/resources/app_icon.png')
LOGO = os.path.join(os.path.dirname(os.path.dirname(APP)), 'docs/logo.png')

# The art's grid: the head 20 wide from column 4, the shoulders under it.
W, H = 28, 27
HEAD_X, HEAD_Y, HEAD_W, HEAD_H = 4, 1, 20, 20

# Prismarine, dark to pale.
STONE = [(18, 54, 58), (30, 80, 80), (48, 112, 106), (74, 146, 132),
         (112, 184, 164), (156, 216, 194)]
EYE_EDGE, EYE, EYE_CORE = (24, 204, 112), (70, 255, 158), (206, 255, 226)
GLOW = (46, 255, 150)


def stone(rng, level):
    """A prismarine tone around `level` (0 dark to 5 pale), mottled."""
    return STONE[max(0, min(5, level + rng.choice([-1, 0, 0, 0, 1])))]


def draw_art():
    """The grid's colours (None outside the figure) and the eyes' cells."""
    rng = random.Random(202)
    art = [[None] * W for _ in range(H)]
    eyes = set()
    # Blotches two cells wide give the stone its patches.
    patch = [[rng.choice([2, 2, 3, 3, 3, 4]) for _ in range(W // 2 + 1)]
             for _ in range(H // 2 + 1)]

    def put(x, y, level):
        art[y][x] = stone(rng, level)

    # The shoulders: a darker slab wider than the head, a paler seam down
    # the middle.
    for y in range(HEAD_Y + HEAD_H, H):
        for x in range(W):
            level = patch[y // 2][x // 2] - 2
            if y == HEAD_Y + HEAD_H:
                level -= 1
            if x in (13, 14) and y > HEAD_Y + HEAD_H:
                level += 2
            put(x, y, level)
    # The head.
    for j in range(HEAD_H):
        for i in range(HEAD_W):
            x, y = HEAD_X + i, HEAD_Y + j
            level = patch[y // 2][x // 2]
            if i in (0, HEAD_W - 1):
                level -= 2  # the sides fall away
            if j < 2:
                level -= 1  # the helmet's top band
            if j in (5, 6):
                level -= 3 if j == 6 else 2  # the brow's ridge and shadow
            if j >= 17:
                level -= 1  # the jaw
            put(x, y, level)
    # The crest on the helmet.
    for i in (9, 10):
        for j in (0, 1, 2):
            art[HEAD_Y + j][HEAD_X + i] = STONE[4 if j < 2 else 5]
    # The eye sockets and the eyes, under the brow.
    for j in (7, 8):
        for i in list(range(2, 8)) + list(range(12, 18)):
            art[HEAD_Y + j][HEAD_X + i] = STONE[0]
    for j in (7, 8):
        for i in list(range(3, 8)) + list(range(12, 17)):
            x, y = HEAD_X + i, HEAD_Y + j
            core = j == 7 and i in (4, 5, 6, 13, 14, 15)
            edge = i in (3, 16)
            art[y][x] = EYE_CORE if core else EYE_EDGE if edge else EYE
            eyes.add((x, y))
    # The nose's bridge between them, paler, down to the cheeks.
    for j in range(7, 12):
        for i in (9, 10):
            art[HEAD_Y + j][HEAD_X + i] = STONE[4 if j < 11 else 3]
    # The mouth: a dark slot with two paler teeth.
    for i in range(5, 15):
        art[HEAD_Y + 14][HEAD_X + i] = STONE[0]
        art[HEAD_Y + 15][HEAD_X + i] = STONE[1]
    for i in (7, 12):
        art[HEAD_Y + 14][HEAD_X + i] = STONE[3]
    return art, eyes


# The warrior's head as the slice holds it: its skin, the skin's glow mask
# (the eyes) and the meshes seen from the front, back to front. The tentacles
# under the chin are its beard. LIFT is how much our light raises the skin.
SKIN = 'textures/skM1_prismarineSoldier_skin.png'
SKIN_GLOW = 'textures/skM1_prismarineSoldier_skin_glowMask.png'
PARTS = ['tentacleBack', 'head', 'mouthNone', 'faceAdditions', 'tentacle']
MESH = 'meshes/skM1_prismarineSoldier_%s.glb'
LIFT = 1.35
# The view: metres across and up (the head is a 1 m cube of 16 texels from
# 3.02 up; the tentacles hang to 2.52), and pixels a metre.
VIEW = (-0.5625, 0.5625, 2.4375, 4.125)
PER_METRE = 64

_TYPES = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16,
          5125: np.uint32, 5126: np.float32}
_COUNTS = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def read_mesh(path):
    """A slice mesh's first batch: positions, texture coordinates (with the
    mesh's own scale and offset applied) and triangles."""
    blob = open(path, 'rb').read()
    n = struct.unpack('<I', blob[12:16])[0]
    doc = json.loads(blob[20:20 + n])
    data = blob[20 + n + 8:]

    def accessor(i):
        a = doc['accessors'][i]
        view = doc['bufferViews'][a['bufferView']]
        kind, count = np.dtype(_TYPES[a['componentType']]), _COUNTS[a['type']]
        start = view.get('byteOffset', 0) + a.get('byteOffset', 0)
        stride = view.get('byteStride') or kind.itemsize * count
        out = np.zeros((a['count'], count), np.float64)
        for row in range(a['count']):
            out[row] = np.frombuffer(data, kind, count, start + row * stride)
        if a.get('normalized'):
            out /= np.iinfo(kind).max
        return out

    mesh = doc['meshes'][0]
    prim = mesh['primitives'][0]
    at = prim['attributes']
    # The first texture coordinate set, whatever prefix the slicer gave it.
    uv = accessor(next(v for k, v in at.items() if k.endswith('TEXCOORD_0')))
    scale_x, scale_y, off_x, off_y = mesh['extras']['uvTransforms']['0']
    uv = uv * (scale_x, scale_y) + (off_x, off_y)
    return (accessor(at['POSITION']), uv,
            accessor(prim['indices']).astype(int).reshape(-1, 3))


def skin_art(slice_dir):
    """The head from the front, drawn from the slice's meshes with a depth
    buffer and the skin's nearest texel: its colours (RGBA), and its eyes."""
    skin = np.asarray(Image.open(os.path.join(slice_dir, SKIN))
                      .convert('RGB'), np.float32)
    mask = np.asarray(Image.open(os.path.join(slice_dir, SKIN_GLOW))
                      .convert('L'))
    side = skin.shape[0]
    x0, x1, y0, y1 = VIEW
    w, h = round((x1 - x0) * PER_METRE), round((y1 - y0) * PER_METRE)
    colour = np.zeros((h, w, 4), np.uint8)
    depth = np.full((h, w), -1e9)
    eyes = np.zeros((h, w), bool)
    for part in PARTS:
        pos, uv, tris = read_mesh(os.path.join(slice_dir, MESH % part))
        sx, sy = (pos[:, 0] - x0) * PER_METRE, (y1 - pos[:, 1]) * PER_METRE
        for a, b, c in tris:
            ax, ay, bx, by, cx, cy = sx[a], sy[a], sx[b], sy[b], sx[c], sy[c]
            den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(den) < 1e-9:
                continue  # edge on
            lx, hx = max(0, int(min(ax, bx, cx))), min(w, int(max(ax, bx, cx)) + 1)
            ly, hy = max(0, int(min(ay, by, cy))), min(h, int(max(ay, by, cy)) + 1)
            if lx >= hx or ly >= hy:
                continue
            py, px = np.mgrid[ly:hy, lx:hx] + 0.5
            wa = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / den
            wb = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / den
            wc = 1 - wa - wb
            z = wa * pos[a, 2] + wb * pos[b, 2] + wc * pos[c, 2]
            hit = (wa >= 0) & (wb >= 0) & (wc >= 0) & (z > depth[ly:hy, lx:hx])
            if not hit.any():
                continue
            u = wa * uv[a, 0] + wb * uv[b, 0] + wc * uv[c, 0]
            v = wa * uv[a, 1] + wb * uv[b, 1] + wc * uv[c, 1]
            tx = np.clip((u * side).astype(int), 0, side - 1)[hit]
            ty = np.clip((v * side).astype(int), 0, side - 1)[hit]
            lit = np.minimum(255, skin[ty, tx] * LIFT)
            colour[ly:hy, lx:hx][hit] = np.concatenate(
                [lit, np.full((len(tx), 1), 255.0)], axis=1)
            depth[ly:hy, lx:hx][hit] = z[hit]
            eyes[ly:hy, lx:hx][hit] = mask[ty, tx] > 127
    # What stands proud of the face (the brow, the tentacles) shades the
    # texels just under and beside it.
    reach = PER_METRE // 16
    shaded = np.zeros((h, w), bool)
    shaded[reach:, reach:] = (depth[:-reach, :-reach] >
                              depth[reach:, reach:] + 0.03)
    colour[shaded & ~eyes, :3] = (colour[shaded & ~eyes, :3] * 0.72).astype(
        np.uint8)
    colour[eyes, :3] = EYE
    return Image.fromarray(colour, 'RGBA'), Image.fromarray(
        (eyes * 255).astype(np.uint8), 'L')


def squircle_mask(size, box, radius):
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def render(size=1024, slice_dir=None):
    s = size / 1024
    # The tile: Apple's grid leaves a margin of 100 in 1024.
    box = (round(100 * s), round(100 * s), round(924 * s), round(924 * s))
    side = box[2] - box[0]
    mask = squircle_mask(size, box, round(186 * s))

    # The sea behind: dark at the top, a little light low behind the head.
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / size
    top, low = np.array([6, 20, 30]), np.array([14, 58, 66])
    back = top + (low - top) * yy[..., None]
    halo = np.clip(1 - np.hypot(xx - 0.5, yy - 0.47) / 0.42, 0, 1) ** 2
    back = back + halo[..., None] * np.array([10, 46, 44])

    figure = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    glow = Image.new('RGB', (size, size), (0, 0, 0))
    if slice_dir is None:
        # The drawing, each cell a square; the shoulders run off the tile.
        art, eyes = draw_art()
        cell = side * 0.0305
        ox = size / 2 - W * cell / 2
        oy = box[1] + side * 0.085
        fd, gd = ImageDraw.Draw(figure), ImageDraw.Draw(glow)
        for y in range(H):
            for x in range(W):
                c = art[y][x]
                if c is None:
                    continue
                r = (round(ox + x * cell), round(oy + y * cell),
                     round(ox + (x + 1) * cell), round(oy + (y + 1) * cell))
                fd.rectangle(r, fill=c + (255,))
                if (x, y) in eyes:
                    gd.rectangle(r, fill=GLOW)
    else:
        # The real head and its beard, as tall as the tile allows.
        art, eyes = skin_art(slice_dir)
        tall = round(side * 0.86)
        wide = round(tall * art.width / art.height)
        at = ((size - wide) // 2, box[1] + (side - tall) // 2)
        figure.paste(art.resize((wide, tall), Image.NEAREST), at)
        lit = Image.new('RGB', (wide, tall), GLOW)
        glow.paste(lit, at, eyes.resize((wide, tall), Image.NEAREST))
    # A shadow under the figure, so it stands off the sea.
    shadow = figure.split()[3].filter(ImageFilter.GaussianBlur(18 * s))
    shade = np.asarray(shadow, np.float32)[..., None] / 255
    back = back * (1 - 0.55 * shade)

    img = Image.fromarray(np.clip(back, 0, 255).astype(np.uint8), 'RGB')
    img.paste(figure, (0, 0), figure)
    # The eyes' light: a tight bloom and a wide one, added.
    out = np.asarray(img, np.float32)
    for blur, gain in ((14, 0.9), (60, 0.75)):
        g = np.asarray(glow.filter(ImageFilter.GaussianBlur(blur * s)),
                       np.float32)
        out = out + g * gain
    img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), 'RGB')

    # A thin pale rim on the tile, then the tile's shape.
    rim = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        box, radius=round(186 * s), outline=(150, 230, 210, 70),
        width=max(1, round(5 * s)))
    img = img.convert('RGBA')
    img.alpha_composite(rim)
    img.putalpha(mask)
    return img


def logo(slice_dir=None, tall=640):
    """The head alone on nothing, for a page: the same figure and eye light
    without the tile and the sea."""
    if slice_dir is None:
        art, eyes = draw_art()
        cell = tall // H
        figure = Image.new('RGBA', (W * cell, H * cell), (0, 0, 0, 0))
        lit = Image.new('L', figure.size, 0)
        fd, ld = ImageDraw.Draw(figure), ImageDraw.Draw(lit)
        for y in range(H):
            for x in range(W):
                if art[y][x] is not None:
                    r = (x * cell, y * cell, (x + 1) * cell - 1,
                         (y + 1) * cell - 1)
                    fd.rectangle(r, fill=art[y][x] + (255,))
                    if (x, y) in eyes:
                        ld.rectangle(r, fill=255)
    else:
        art, eyes = skin_art(slice_dir)
        size = (round(tall * art.width / art.height), tall)
        figure = art.resize(size, Image.NEAREST)
        lit = eyes.resize(size, Image.NEAREST)
    # Room around for the eyes' light, which is laid over as its own colour.
    pad = tall // 8
    out = Image.new('RGBA', (figure.width + 2 * pad, figure.height + 2 * pad),
                    (0, 0, 0, 0))
    out.alpha_composite(figure, (pad, pad))
    spread = Image.new('L', out.size, 0)
    spread.paste(lit, (pad, pad))
    for blur, gain in ((tall / 70, 0.85), (tall / 16, 0.6)):
        halo = spread.filter(ImageFilter.GaussianBlur(blur)).point(
            lambda v, g=gain: int(min(255, v * g)))
        out.alpha_composite(Image.merge('RGBA', (
            Image.new('L', out.size, GLOW[0]), Image.new('L', out.size, GLOW[1]),
            Image.new('L', out.size, GLOW[2]), halo)))
    return out


def option(name):
    for a in sys.argv[1:]:
        if a.startswith(f'--{name}='):
            return a.split('=', 1)[1]
    return None


def main():
    if option('logo'):
        logo(option('slice')).save(option('logo'))
        return
    master = render(1024, option('slice'))
    if option('preview'):
        master.save(option('preview'))
        return
    for n in (16, 32, 64, 128, 256, 512, 1024):
        icon = master if n == 1024 else master.resize((n, n), Image.LANCZOS)
        icon.save(os.path.join(MAC, f'app_icon_{n}.png'))
    master.save(WIN, sizes=[(n, n) for n in (16, 32, 48, 64, 128, 256)])
    os.makedirs(os.path.dirname(LINUX), exist_ok=True)
    master.resize((256, 256), Image.LANCZOS).save(LINUX)
    mark = logo(option('slice'))
    mark.resize((round(mark.width * 400 / mark.height), 400),
                Image.LANCZOS).save(LOGO)
    print('wrote the icons and', LOGO)

if __name__ == '__main__':
    main()
