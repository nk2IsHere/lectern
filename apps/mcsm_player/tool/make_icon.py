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
from PIL import Image, ImageDraw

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
# The tile behind the head: one flat dark green.
BACK = (9, 43, 33)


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
# The view, one pixel a texel: the head is a cube of 16 texels of 0.063 m
# from 3.024 up, the brow's crest one texel above it, the tentacles eight
# below.
TEXEL = 0.063
VIEW = (-8 * TEXEL, 8 * TEXEL, 3.024 - 8 * TEXEL, 4.032 + TEXEL)
PER_METRE = 1 / TEXEL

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
    reach = 1
    shaded = np.zeros((h, w), bool)
    shaded[reach:, reach:] = (depth[:-reach, :-reach] >
                              depth[reach:, reach:] + 0.03)
    colour[shaded & ~eyes, :3] = (colour[shaded & ~eyes, :3] * 0.72).astype(
        np.uint8)
    colour[eyes, :3] = EYE
    return Image.fromarray(colour, 'RGBA'), Image.fromarray(
        (eyes * 255).astype(np.uint8), 'L')


def drawn_art():
    """The stand-in drawing as a picture, one pixel a cell, and its eyes."""
    art, eyes = draw_art()
    colour = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    lit = Image.new('L', (W, H), 0)
    for y in range(H):
        for x in range(W):
            if art[y][x] is not None:
                colour.putpixel((x, y), art[y][x] + (255,))
            if (x, y) in eyes:
                lit.putpixel((x, y), 255)
    return colour, lit


def figure(slice_dir, cell, rows=None):
    """The head (its top [rows] rows) with each texel [cell] pixels square,
    never filtered. The eyes' light falls on the texels round them, worked
    out a texel at a time so every edge stays hard."""
    art, eyes = drawn_art() if slice_dir is None else skin_art(slice_dir)
    lit = np.asarray(eyes, np.float32) / 255
    near = np.zeros_like(lit)
    for dy, dx, gain in ((0, 1, 0.34), (0, -1, 0.34), (1, 0, 0.3),
                         (-1, 0, 0.3), (1, 1, 0.14), (1, -1, 0.14),
                         (-1, 1, 0.14), (-1, -1, 0.14), (0, 2, 0.1),
                         (0, -2, 0.1), (2, 0, 0.08), (-2, 0, 0.08)):
        moved = np.roll(lit, (dy, dx), (0, 1))
        near = np.maximum(near, moved * gain)
    near = near * (1 - lit)
    px = np.asarray(art, np.float32).copy()
    px[..., :3] += (np.array(GLOW, np.float32) - px[..., :3]) * near[..., None]
    art = Image.fromarray(np.clip(px, 0, 255).astype(np.uint8), 'RGBA')
    if rows is not None:
        art = art.crop((0, 0, art.width, rows))
    return art.resize((art.width * cell, art.height * cell), Image.NEAREST)


def squircle_mask(size, box, radius):
    """The tile's shape, its edge smoothed (the edge alone; the art is not)."""
    k = 4
    mask = Image.new('L', (size * k, size * k), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [v * k for v in box], radius=radius * k, fill=255)
    return mask.resize((size, size), Image.BOX)


def render(size=1024, slice_dir=None):
    """The icon at [size], drawn for that size: every texel a whole number
    of pixels on one flat dark green, so nothing is resampled. From 128 up
    the head stands on a tile inside Apple's margin; under that the tile
    fills the icon, and at 16 the face alone does."""
    real = slice_dir is not None
    if size <= 16 and real:
        # The face is 16 texels square under the crest's row.
        return figure(slice_dir, 1, rows=17).crop((0, 1, 16, 17))
    margin = round(100 * size / 1024) if size >= 128 else 0
    box = (margin, margin, size - margin, size - margin)
    side = box[2] - box[0]

    # The head as tall as the tile allows in whole pixels a texel; the
    # drawing's shoulders run off the tile's foot.
    rows, cols = (25, 16) if real else (H, W)
    cell = max(1, int(side * (0.86 if real else 0.84) / rows))
    art = figure(slice_dir, cell)
    at = ((size - cols * cell) // 2,
          box[1] + ((side - rows * cell) // 2 if real else round(side * 0.085)))
    img = Image.new('RGBA', (size, size), BACK + (255,))
    img.alpha_composite(art, at)
    img.putalpha(squircle_mask(size, box, round(side * 0.2257)))
    return img


def logo(slice_dir=None, cell=16):
    """The head alone on nothing, for a page: each texel [cell] pixels
    square."""
    return figure(slice_dir, cell)


def option(name):
    for a in sys.argv[1:]:
        if a.startswith(f'--{name}='):
            return a.split('=', 1)[1]
    return None


def main():
    where = option('slice')
    if option('logo'):
        logo(where).save(option('logo'))
        return
    if option('preview'):
        render(1024, where).save(option('preview'))
        return
    # Every size drawn for itself.
    icons = {n: render(n, where) for n in (16, 32, 48, 64, 128, 256, 512, 1024)}
    for n in (16, 32, 64, 128, 256, 512, 1024):
        icons[n].save(os.path.join(MAC, f'app_icon_{n}.png'))
    ico = [icons[n] for n in (256, 128, 64, 48, 32, 16)]
    ico[0].save(WIN, sizes=[i.size for i in ico], append_images=ico[1:])
    os.makedirs(os.path.dirname(LINUX), exist_ok=True)
    icons[256].save(LINUX)
    logo(where).save(LOGO)
    print('wrote the icons and', LOGO)

if __name__ == '__main__':
    main()
