#!/usr/bin/env python3
"""A pad's button glyphs in the style of S2's Xbox legend glyphs.

S2's PC data has the Xbox glyphs of its legend (ui_legend_faceButtonDown and
the rest, 32 texels square) and no PlayStation or Nintendo glyphs. This tool
makes them from S2's own pictures. The face buttons are S2's dark disc with
the letter taken out and the PlayStation symbol or Nintendo's letter drawn
in. The shoulder buttons are S2's with their letters replaced. The triggers
and the small buttons of the pads' middle (View, Menu, Share, Options, minus
and plus) are drawn in the shading of S2's shoulder buttons. The menus pick
the set by the pad in use and the Button Prompts setting:

    python3 apps/mcsm_player/tool/pad_glyphs/pad_glyphs.py

reads `$MCSM_DATA/converted/game/s2/textures` and writes
`mods/ui/s2/textures/pad_*.png`, which the menus read through the S2
overlay. `--sheet=<png>` also writes every set at four times 32 texels and
at the hint line's 38 pixels.

It also writes the stones of the QTE prompts' shapes,
`prompt_stone_*.png`: 16 by 16 blocks in three shades of the PlayStation
symbols' colours and of Nintendo's light grey, as S2's letters are made of
blocks of their colour (ui_quicktimeEvent_PromptFacebuttonDownInner). The
UI mod extrudes the shapes and draws them with these.

Needs Python 3 and nothing else.
"""
import argparse
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(HERE))))
OUT = os.path.join(REPO, 'mods', 'ui', 's2', 'textures')
sys.path.insert(0, HERE)
from pad_art import (blank, bright, body, cells, copy, grid, mix, over, read_png, rounded, seg, text,  # noqa: E402
                     write_png)


def game_dir():
    data = os.environ.get('MCSM_DATA') or os.path.join(REPO, 'data')
    return os.path.join(data, 'converted', 'game')


# The disc's flat inside and its centre [LOCAL S2 ui_legend_faceButtonDown].
DISC = (0x15, 0x18, 0x19, 255)
C = 16.0


def blank_disc(rows):
    """S2's face button with its letter taken out. The letter is inside a
    radius of 12.5 texels of the centre, where the disc is flat."""
    out = copy(rows)
    for y in range(32):
        for x in range(32):
            if math.hypot(x + 0.5 - C, y + 0.5 - C) < 12.5:
                out[y][x] = DISC
    return out


def letter(rows):
    """The texels of the letter of an S2 face button as (dx, dy, k) about the
    centre of its box, k from 0 at the disc's colour to 1 at the letter's."""
    pts = [(x, y, rows[y][x]) for y in range(32) for x in range(32)
           if math.hypot(x + 0.5 - C, y + 0.5 - C) < 12.5 and bright(rows[y][x]) > bright(DISC) + 8]
    top = max(bright(p) for _, _, p in pts)
    x0, x1 = min(x for x, _, _ in pts), max(x for x, _, _ in pts)
    y0, y1 = min(y for _, y, _ in pts), max(y for _, y, _ in pts)
    cx, cy = (x0 + x1 + 1) // 2, (y0 + y1 + 1) // 2
    return [(x - cx, y - cy, (bright(p) - bright(DISC)) / (top - bright(DISC))) for x, y, p in pts]


def stamp_letter(rows, pts, colour):
    for dx, dy, k in pts:
        rows[16 + dy][16 + dx] = mix(colour, DISC, k)


def edge(rows, mask, colour):
    """Draws the texels of [mask] in [colour] with a darker texel beside each
    on the outside, as S2's letters have."""
    dark = mix(colour, DISC, 0.45)
    for x, y in mask:
        for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if q not in mask:
                rows[q[1]][q[0]] = dark
    for x, y in mask:
        rows[y][x] = colour


def mask(test):
    return {(x, y) for y in range(32) for x in range(32) if cells(test)(x, y)}


# PlayStation's symbols in the grid of S2's letters, 16 texels with strokes
# of three texels and one darker texel at each side.
def _tri(x, y, d):
    a, b, c = (C, C - 7.5), (C - 7.5, C + 5.5), (C + 7.5, C + 5.5)
    return min(seg(x, y, *a, *b), seg(x, y, *b, *c), seg(x, y, *c, *a)) < d


PIXEL_PS = {
    'cross': (lambda x, y: min(abs((x - C) - (y - C)), abs((x - C) + (y - C))) < 1.6
              and max(abs(x - C), abs(y - C)) < 7, (0x5c, 0x9d, 0xff, 255)),
    'circle': (lambda x, y: 4.0 < math.hypot(x - C, y - C) < 6.7, (0xff, 0x45, 0x4d, 255)),
    'square': (lambda x, y: 3.8 < max(abs(x - C), abs(y - C)) < 6.6, (0xee, 0x6a, 0xcc, 255)),
    'triangle': (lambda x, y: _tri(x, y, 1.2), (0x2e, 0xd0, 0x9a, 255)),
}

NX_GREY = (0xe4, 0xe4, 0xe4, 255)

def trigger(label, left):
    """A trigger seen from the front with [label] on it, its outer top corner
    rounder than the rest."""
    g = blank(32)
    r = (13, 4, 4, 4) if left else (4, 13, 4, 4)

    def test(x, y):
        return rounded(x, y, 4, 3, 28, 27, r)

    body(g, test, 3, 27)
    text(g, label, 8, 11)
    return g


def pill(lines):
    """A small button of a pad's middle, an oval with the symbol [lines]."""
    g = blank(32)

    def test(x, y):
        return rounded(x, y, 2, 6, 30, 26, (10, 10, 10, 10))

    body(g, test, 6, 26)
    grid(g, lines, 16 - len(lines[0]) // 2 - 1, 16 - len(lines) // 2 - 1)
    return g


SYMBOLS = {
    'menu': ['###########', '...........', '...........', '...........', '###########', '...........',
             '...........', '...........', '###########'],
    'view': ['######.....', '#....#.....', '#....#.....', '#...#######', '#...##....#', '######....#',
             '....#.....#', '....#.....#', '....#######'],
    'share': ['.....#.....', '....###....', '...#.#.#...', '..#..#..#..', '.....#.....', '##...#...##',
              '#.........#', '#.........#', '###########'],
    'minus': ['...........', '...........', '...........', '...........', '###########', '...........',
              '...........', '...........', '...........'],
    'plus': ['.....#.....', '.....#.....', '.....#.....', '.....#.....', '###########', '.....#.....',
             '.....#.....', '.....#.....', '.....#.....'],
}


def relabel(src, boxes, label, at):
    """S2's shoulder glyph [src] with the bright texels in [boxes] filled with
    the body's colour of their row and [label] drawn at [at]."""
    g = copy(src)
    for x0, y0, x1, y1 in boxes:
        for y in range(y0, y1 + 1):
            dark = [g[y][x] for x in range(x0, x1 + 1) if bright(g[y][x]) <= 60 and g[y][x][3] > 200]
            fill = tuple(round(sum(p[i] for p in dark) / len(dark)) for i in range(4)) if dark else DISC
            for x in range(x0, x1 + 1):
                if bright(g[y][x]) > 60:
                    g[y][x] = fill
    text(g, label, *at)
    return g


def make(src):
    def load(name):
        return read_png(os.path.join(src, name + '.png'))

    disc = blank_disc(load('ui_legend_faceButtonDown'))
    out = {}
    for name, (test, colour) in PIXEL_PS.items():
        g = copy(disc)
        edge(g, mask(test), colour)
        out[f'ps_{name}'] = g
    # Nintendo's letters by the place of their button, B at the bottom, A at
    # the right, Y at the left and X at the top, drawn from S2's letters of
    # those names.
    for name, s2 in (('b', 'ui_legend_faceButtonRight'), ('a', 'ui_legend_faceButtonDown'),
                     ('y', 'ui_legend_faceButtonUp'), ('x', 'ui_legend_faceButtonLeft')):
        g = copy(disc)
        stamp_letter(g, letter(load(s2)), NX_GREY)
        out[f'switch_{name}'] = g
    lb, rb = load('ui_legend_shoulderButtonLeft'), load('ui_legend_shoulderButtonRight')
    out['ps_l1'] = relabel(lb, [(18, 10, 27, 21)], '1', (19, 11))
    out['ps_r1'] = relabel(rb, [(14, 10, 23, 21)], '1', (15, 11))
    out['switch_l'] = relabel(lb, [(8, 10, 27, 21)], 'L', (14, 11))
    out['switch_r'] = relabel(rb, [(4, 10, 23, 21)], 'R', (11, 11))
    for name, label, left in (('xbox_lt', 'LT', True), ('xbox_rt', 'RT', False), ('ps_l2', 'L2', True),
                              ('ps_r2', 'R2', False), ('switch_zl', 'ZL', True), ('switch_zr', 'ZR', False)):
        out[name] = trigger(label, left)
    for name, sym in (('xbox_view', 'view'), ('xbox_menu', 'menu'), ('ps_share', 'share'),
                      ('ps_options', 'menu'), ('switch_minus', 'minus'), ('switch_plus', 'plus')):
        out[name] = pill(SYMBOLS[sym])
    return out


# The stones' colours: the PlayStation symbols' and Nintendo's light grey.
STONES = {'ps_cross': PIXEL_PS['cross'][1], 'ps_circle': PIXEL_PS['circle'][1],
          'ps_square': PIXEL_PS['square'][1], 'ps_triangle': PIXEL_PS['triangle'][1],
          'light': (0xd8, 0xd8, 0xd8, 255)}


def stone(colour, seed):
    """16 by 16 blocks in runs of one to four along a row, each run one of
    three shades of [colour], the shades of S2's letters' stones."""
    import random
    r = random.Random(seed)
    rows = []
    for _ in range(16):
        row = []
        while len(row) < 16:
            k = r.choice((0.86, 1.0, 1.08))
            px = tuple(min(255, round(c * k)) for c in colour[:3]) + (255,)
            row += [px] * r.choice((1, 2, 2, 3, 4))
        rows.append(row[:16])
    return rows


def sheet(src, made, path):
    """Writes the sets in rows, each glyph at 128 pixels and at the hint
    line's 38 pixels, Xbox, PlayStation and Nintendo."""
    def s2(n):
        return read_png(os.path.join(src, n + '.png'))

    rows = [
        [s2('ui_legend_faceButtonDown'), s2('ui_legend_faceButtonRight'), s2('ui_legend_faceButtonLeft'),
         s2('ui_legend_faceButtonUp'), s2('ui_legend_shoulderButtonLeft'), s2('ui_legend_shoulderButtonRight'),
         made['xbox_lt'], made['xbox_rt'], made['xbox_view'], made['xbox_menu']],
        [made[f'ps_{n}'] for n in ('cross', 'circle', 'square', 'triangle', 'l1', 'r1', 'l2', 'r2', 'share',
                                   'options')],
        [made[f'switch_{n}'] for n in ('b', 'a', 'y', 'x', 'l', 'r', 'zl', 'zr', 'minus', 'plus')],
    ]
    bg, cell, size, small = (0x2a, 0x37, 0x2c, 255), 140, 128, 38
    line = size + small + 24
    canvas = [[bg] * (cell * 10 + 20) for _ in range(len(rows) * line + 20)]

    def put(g, ox, oy, n):
        # n by n pixels from 4 by 4 samples each, near the menus' filtering.
        src_n = len(g)
        for y in range(n):
            for x in range(n):
                acc = [0.0] * 4
                for j in range(4):
                    for i in range(4):
                        p = g[min(src_n - 1, int((y + (j + 0.5) / 4) * src_n / n))][
                            min(src_n - 1, int((x + (i + 0.5) / 4) * src_n / n))]
                        a = p[3] / 255
                        for c in range(3):
                            acc[c] += p[c] * a
                        acc[3] += a
                k = acc[3] / 16
                if k > 0:
                    canvas[oy + y][ox + x] = over(canvas[oy + y][ox + x],
                                                  tuple(round(acc[c] / acc[3]) for c in range(3)) + (255,), k)

    for r, row in enumerate(rows):
        for i, g in enumerate(row):
            ox, oy = 10 + i * cell, 10 + r * line
            put(g, ox + (cell - size) // 2, oy, size)
            put(g, ox + (cell - small) // 2, oy + size + 8, small)
    write_png(path, canvas)


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--sheet', default=None, help='Also writes every set on one sheet to this PNG.')
    p.add_argument('--out', default=OUT, help='The folder for the glyphs, the UI mod\'s S2 textures by default.')
    a = p.parse_args()
    src = os.path.join(game_dir(), 's2', 'textures')
    if not os.path.isdir(src):
        raise SystemExit(f'S2\'s textures are not in {src}. Convert the S2 season into the game folder first.')
    made = make(src)
    os.makedirs(a.out, exist_ok=True)
    for name, g in made.items():
        write_png(os.path.join(a.out, f'pad_{name}.png'), g)
    print(f'{len(made)} glyphs in {a.out}')
    for i, (name, colour) in enumerate(STONES.items()):
        write_png(os.path.join(a.out, f'prompt_stone_{name}.png'), stone(colour, i + 1))
    print(f'{len(STONES)} stones in {a.out}')
    if a.sheet:
        sheet(src, made, a.sheet)
        print(f'sheet: {a.sheet}')


if __name__ == '__main__':
    main()
