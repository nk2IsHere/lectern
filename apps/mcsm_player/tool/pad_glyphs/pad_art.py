"""PNG files and the drawing steps of the pad glyphs, in plain Python.

A picture is a list of rows of RGBA tuples. Shapes are tests of a point in
texel units, drawn by their cover of a grid of samples in each texel.
"""
import math
import struct
import zlib


def read_png(path):
    """Returns the rows of RGBA tuples of an 8-bit RGB or RGBA PNG."""
    d = open(path, 'rb').read()
    if d[:8] != b'\x89PNG\r\n\x1a\n':
        raise SystemExit(f'{path} is not a PNG.')
    i, idat = 8, b''
    while i < len(d):
        n, = struct.unpack('>I', d[i:i + 4])
        kind, body = d[i + 4:i + 8], d[i + 8:i + 8 + n]
        i += 12 + n
        if kind == b'IHDR':
            w, h, depth, colour, _, _, interlace = struct.unpack('>IIBBBBB', body)
        elif kind == b'IDAT':
            idat += body
    if depth != 8 or interlace != 0 or colour not in (2, 6):
        raise SystemExit(f'{path} is not an 8-bit RGB or RGBA PNG.')
    bpp = 4 if colour == 6 else 3
    raw, stride, prev, p, rows = zlib.decompress(idat), w * bpp, bytearray(w * bpp), 0, []
    for _ in range(h):
        f = raw[p]
        cur = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        for x in range(stride):
            a = cur[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                cur[x] = (cur[x] + a) & 255
            elif f == 2:
                cur[x] = (cur[x] + b) & 255
            elif f == 3:
                cur[x] = (cur[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                cur[x] = (cur[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append([tuple(cur[x * bpp:x * bpp + bpp]) + ((255,) if bpp == 3 else ()) for x in range(w)])
        prev = cur
    return rows


def write_png(path, rows):
    h, w = len(rows), len(rows[0])
    raw = b''.join(b'\x00' + bytes(v for px in row for v in px) for row in rows)

    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))

    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def copy(rows):
    return [list(r) for r in rows]


def blank(n):
    return [[(0, 0, 0, 0)] * n for _ in range(n)]


def bright(px):
    return max(px[:3])


def mix(a, b, k):
    """[a] over [b] at [k], the alpha of the result the larger one's."""
    return tuple(round(a[i] * k + b[i] * (1 - k)) for i in range(3)) + (max(a[3], b[3]),)


def over(dst, src, k):
    """[src] drawn over [dst] with the cover [k]."""
    a = src[3] / 255 * k
    out_a = a + dst[3] / 255 * (1 - a)
    if out_a <= 0:
        return (0, 0, 0, 0)
    rgb = [(src[i] * a + dst[i] * dst[3] / 255 * (1 - a)) / out_a for i in range(3)]
    return tuple(round(v) for v in rgb) + (round(out_a * 255),)


def cover(test, x, y, n=4):
    """The part of the texel at x, y that [test] covers, from n by n samples."""
    hits = sum(test(x + (i + 0.5) / n, y + (j + 0.5) / n) for i in range(n) for j in range(n))
    return hits / (n * n)


def cells(test):
    """The texels whose centre [test] covers, for hard pixel shapes."""
    return lambda x, y: test(math.floor(x) + 0.5, math.floor(y) + 0.5)


def seg(px, py, ax, ay, bx, by):
    """The distance of a point from the segment from a to b."""
    vx, vy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy)))
    return math.hypot(px - ax - t * vx, py - ay - t * vy)


def rounded(x, y, x0, y0, x1, y1, radii):
    """True for x, y inside the box from x0, y0 to x1, y1 with the corner
    [radii] in the order top left, top right, bottom right, bottom left."""
    if not (x0 <= x <= x1 and y0 <= y <= y1):
        return False
    tl, tr, br, bl = radii
    for r, cx, cy, left, top in ((tl, x0 + tl, y0 + tl, True, True), (tr, x1 - tr, y0 + tr, False, True),
                                 (br, x1 - br, y1 - br, False, False), (bl, x0 + bl, y1 - bl, True, False)):
        in_x = x < cx if left else x > cx
        in_y = y < cy if top else y > cy
        if r > 0 and in_x and in_y and math.hypot(x - cx, y - cy) > r:
            return False
    return True


# Letters 7 texels wide and 11 high with strokes of one texel. A glyph draws
# them white with a grey texel beside each, as S2's shoulder glyphs draw
# their letters [LOCAL S2 ui_legend_shoulderButtonLeft].
FONT = {
    '1': ['...#...', '..##...', '.#.#...', '...#...', '...#...', '...#...', '...#...', '...#...', '...#...',
          '...#...', '.#####.'],
    '2': ['.#####.', '#.....#', '......#', '......#', '.....#.', '....#..', '...#...', '..#....', '.#.....',
          '#......', '#######'],
    'L': ['#......'] * 10 + ['#######'],
    'T': ['#######'] + ['...#...'] * 10,
    'R': ['######.', '#.....#', '#.....#', '#.....#', '######.', '#..#...', '#...#..', '#....#.', '#.....#',
          '#.....#', '#.....#'],
    'Z': ['#######', '......#', '.....#.', '.....#.', '....#..', '...#...', '..#....', '.#.....', '.#.....',
          '#......', '#######'],
}


def text(rows, s, x0, y0, white=(0xff, 0xff, 0xff, 255), grey=(0xa7, 0xa8, 0xa8, 255), gap=2):
    """Draws [s] in [FONT] with its top left at x0, y0, the grey texels right
    of and under the white ones."""
    on = set()
    for k, ch in enumerate(s):
        on |= {(x0 + k * (7 + gap) + i, y0 + j) for j, r in enumerate(FONT[ch]) for i, c in enumerate(r) if c == '#'}
    for x, y in on:
        for q in ((x + 1, y), (x, y + 1)):
            if q not in on:
                rows[q[1]][q[0]] = grey
    for x, y in on:
        rows[y][x] = white


def grid(rows, lines, x0, y0, white=(0xff, 0xff, 0xff, 255), grey=(0xa7, 0xa8, 0xa8, 255)):
    """Draws the '#' cells of [lines] as [text] draws a letter."""
    on = {(x0 + i, y0 + j) for j, r in enumerate(lines) for i, c in enumerate(r) if c == '#'}
    for x, y in on:
        for q in ((x + 1, y), (x, y + 1)):
            if q not in on:
                rows[q[1]][q[0]] = grey
    for x, y in on:
        rows[y][x] = white


def body(rows, test, top, bottom):
    """Draws a button's dark body in the shading of S2's shoulder glyphs, a
    grey rim along its top, the body darker towards the bottom and a soft
    shadow under it [LOCAL S2 ui_legend_shoulderButtonLeft]."""
    hi, lo, rim = (0x3c, 0x40, 0x42), (0x0c, 0x0e, 0x0e), (0x56, 0x59, 0x5a)
    for y in range(len(rows)):
        for x in range(len(rows[y])):
            shadow = cover(lambda u, v: test(u, v - 1.5), x, y)
            if shadow > 0:
                rows[y][x] = over(rows[y][x], (0, 0, 0, 255), shadow * 0.35)
    for y in range(len(rows)):
        for x in range(len(rows[y])):
            k = cover(test, x, y)
            if k <= 0:
                continue
            t = min(1.0, max(0.0, (y + 0.5 - top) / (bottom - top)))
            c = tuple(round(hi[i] * (1 - t) + lo[i] * t) for i in range(3))
            # The rim is made of the texels that the shape moved down by 1.5
            # texels leaves.
            edge = 1 - cover(lambda u, v: test(u, v - 1.5), x, y)
            if edge > 0 and t < 0.5:
                c = tuple(round(c[i] + (rim[i] - c[i]) * edge * (1 - 2 * t)) for i in range(3))
            rows[y][x] = over(rows[y][x], c + (255,), k)
