#!/usr/bin/env python3
"""Our own UI kit for the setup before any install is found.

The release ships no game art, so the setup's first screens draw with this
kit: flat panels, rows, buttons, a slider, a toggle arrow, a back icon, the
episode select's button, card frame, shade and glyphs in the plain style of
S2's menus, drawn here shape by shape from a few colours. S1's look of the
menu draws with it too, as S1 has none of these textures.
No texture of the game is read, copied or traced. Each picture has the name
and the size of the kit's texture it stands in for, so the kit's
nine-slices cut it as they cut the game's:

    python3 apps/mcsm_player/tool/made_kit/make_kit.py

writes `mods/ui/made/textures/*.png`. Needs Python 3 and nothing else.
"""
import os
import struct
import zlib

OUT = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "mods", "ui", "made", "textures"
)

CLEAR = (0, 0, 0, 0)
BLACK = (0, 0, 0, 255)
SHADE = (0, 0, 0, 110)
PANEL = (8, 10, 12, 235)
EDGE = (190, 196, 200, 255)
FACE = (92, 96, 100, 255)
LIGHT = (150, 156, 160, 255)
DARK = (46, 48, 52, 255)
YELLOW = (240, 228, 96, 255)
WHITE = (255, 255, 255, 255)
GREY = (120, 124, 128, 255)
BLUE = (100, 104, 210, 255)
NIGHT = (26, 27, 30, 255)


class Picture:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = [CLEAR] * (w * h)

    def rect(self, x0, y0, x1, y1, c):
        """Fills the texels from (x0, y0) up to but not including (x1, y1)."""
        for y in range(max(0, y0), min(self.h, y1)):
            row = y * self.w
            for x in range(max(0, x0), min(self.w, x1)):
                self.px[row + x] = c

    def frame(self, x0, y0, x1, y1, t, c):
        self.rect(x0, y0, x1, y0 + t, c)
        self.rect(x0, y1 - t, x1, y1, c)
        self.rect(x0, y0, x0 + t, y1, c)
        self.rect(x1 - t, y0, x1, y1, c)

    def button(self, x0, y0, x1, y1, t):
        """A raised button: an outline, a lighter top, a darker bottom."""
        self.rect(x0, y0, x1, y1, BLACK)
        self.rect(x0 + t, y0 + t, x1 - t, y1 - t, FACE)
        self.rect(x0 + t, y0 + t, x1 - t, y0 + 2 * t, LIGHT)
        self.rect(x0 + t, y1 - 2 * t, x1 - t, y1 - t, DARK)

    def save(self, name):
        raw = b"".join(
            b"\0" + b"".join(bytes(p) for p in self.px[y * self.w:(y + 1) * self.w])
            for y in range(self.h)
        )

        def chunk(kind, data):
            body = kind + data
            return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

        png = b"\x89PNG\r\n\x1a\n"
        png += chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 6, 0, 0, 0))
        png += chunk(b"IDAT", zlib.compress(raw, 9))
        png += chunk(b"IEND", b"")
        with open(os.path.join(OUT, name + ".png"), "wb") as f:
            f.write(png)


def rows(name, w, top, bottom):
    """A list button in four states a quarter of the texture apart: the
    stone, the selection's blue with a yellow frame, the dark fill and the
    dark fill with a yellow frame."""
    p = Picture(w, 512)
    for state in range(4):
        y0 = round(top * 512) + 128 * state
        y1 = round(bottom * 512) + 128 * state
        framed = state in (1, 3)
        x0, x1 = 0, w
        if framed:
            p.frame(x0, y0, x1, y1, 4, YELLOW)
            x0, y0, x1, y1 = x0 + 4, y0 + 4, x1 - 4, y1 - 4
        if state == 0:
            p.button(x0, y0, x1, y1, 3)
        else:
            p.rect(x0, y0, x1, y1, BLACK)
            p.rect(x0 + 3, y0 + 3, x1 - 3, y1 - 3, BLUE if state == 1 else NIGHT)
    p.save(name)


def legend_button():
    """The three-part button, its box at texels 99 to 157 across and 36 to
    92 down, and its selected state half the texture lower with a yellow
    frame four texels outside the box."""
    p = Picture(256, 256)
    for state in range(2):
        dy = 128 * state
        if state:
            p.frame(95, 32 + dy, 161, 96 + dy, 3, YELLOW)
        p.button(99, 36 + dy, 157, 92 + dy, 3)
    p.save("ui_legendButton")


def popup_window():
    p = Picture(64, 64)
    p.rect(0, 0, 64, 64, PANEL)
    p.frame(0, 0, 64, 64, 3, EDGE)
    p.save("ui_popupWindow")


def popup_overlay():
    p = Picture(64, 64)
    p.rect(0, 0, 64, 64, (0, 0, 0, 150))
    p.save("ui_popupOverlay")


def dialog_button():
    p = Picture(512, 512)
    for state in range(4):
        y0, y1 = 10 + 128 * state, 120 + 128 * state
        p.button(0, y0, 512, y1, 6)
        if state % 2 == 1:
            p.frame(0, y0, 512, y1, 6, YELLOW)
    p.save("ui_dialogBox_button")


def slider():
    bar = Picture(128, 56)
    bar.rect(0, 20, 128, 36, BLACK)
    bar.rect(3, 23, 125, 33, DARK)
    bar.save("ui_listSlider_bar")
    for name, edge in (("ui_listSlider_handle", BLACK), ("ui_listSlider_handleSelected", YELLOW)):
        h = Picture(64, 64)
        h.button(12, 8, 52, 56, 4)
        h.frame(12, 8, 52, 56, 4, edge)
        h.save(name)


def _near(px, py, x0, y0, x1, y1, d):
    """True when (px, py) is within [d] of the segment (x0, y0)-(x1, y1)."""
    dx, dy = x1 - x0, y1 - y0
    t = max(0.0, min(1.0, ((px - x0) * dx + (py - y0) * dy) / (dx * dx + dy * dy)))
    return (px - x0 - t * dx) ** 2 + (py - y0 - t * dy) ** 2 <= d * d


def chevron(size, arm, d, left, mid, shift):
    """The texels of a chevron of two strokes [d] from their lines, each
    [arm] texels long, pointing left or right, its box centred on [mid] in
    both axes and then moved [shift] whole texels toward its open side.
    Returns the texels and the centre of their box less [mid]."""
    tip = mid - arm / 2 if left else mid + arm / 2
    end = tip + arm if left else tip - arm
    texels = {
        (x, y)
        for y in range(size)
        for x in range(size)
        if _near(x + 0.5, y + 0.5, tip, mid, end, mid - arm, d)
        or _near(x + 0.5, y + 0.5, tip, mid, end, mid + arm, d)
    }
    xs = [x for x, _ in texels]
    ys = [y for _, y in texels]
    # Snapped to the grid with the box's centre on [mid].
    move = round(mid - (min(xs) + max(xs) + 1) / 2) + (shift if left else -shift)
    texels = {(x + move, y) for x, y in texels}
    xs = [x for x, _ in texels]
    return texels, ((min(xs) + max(xs) + 1) / 2 - mid, (min(ys) + max(ys) + 1) / 2 - mid)


def arrow():
    """An up-pointing chevron in the texels 10 to 54 across and 20 to 44
    down, the region that the kit cuts from the toggle arrow and turns to
    each side."""
    p = Picture(64, 64)
    d = 2.6
    tip, left, right, base = (32.0, 20.0 + d), 10.0 + d, 54.0 - d, 44.0 - d
    for y in range(64):
        for x in range(64):
            cx, cy = x + 0.5, y + 0.5
            if _near(cx, cy, *tip, left, base, d) or _near(cx, cy, *tip, right, base, d):
                p.px[y * 64 + x] = WHITE
    p.save("ui_listToggle_arrow")


def back_icon():
    """A grey disc with a left-pointing chevron in it."""
    p = Picture(64, 64)
    mid = 32.0
    # A chevron in a shape reads centred one texel toward its open side.
    texels, (ox, oy) = chevron(64, 11.0, 2.6, True, mid, 1)
    for y in range(64):
        for x in range(64):
            if (x + 0.5 - mid) ** 2 + (y + 0.5 - mid) ** 2 > 30 ** 2:
                continue
            ink = (x, y) in texels
            p.px[y * 64 + x] = (40, 40, 40, 255) if ink else (200, 200, 200, 255)
    print(f"ui_legend_backIcon: box centre {ox:+.1f}, {oy:+.1f} off the disc's centre")
    p.save("ui_legend_backIcon")


def carousel_button():
    """The episode select's button in four states a quarter of the texture
    apart, as the list rows: its region is texels 4 to 509 across and 15 to
    112 down, the box four texels inside it."""
    p = Picture(512, 512)
    for state in range(4):
        dy = 128 * state
        x0, y0, x1, y1 = 8, 19 + dy, 505, 108 + dy
        if state in (1, 3):
            p.frame(4, 15 + dy, 509, 112 + dy, 4, YELLOW)
        if state == 0:
            p.button(x0, y0, x1, y1, 4)
        else:
            p.rect(x0, y0, x1, y1, BLACK)
            p.rect(x0 + 4, y0 + 4, x1 - 4, y1 - 4, BLUE if state == 1 else NIGHT)
    p.save("ui_carouselDisplay_mainButton")


def card_frame():
    """The frame of an episode card, three white texels at the edge, which
    the select tints white on the selected card and black on the others."""
    p = Picture(376, 212)
    p.frame(0, 0, 376, 212, 3, WHITE)
    p.save("ui_carouselElement_colorHolder")


def card_shade():
    """The shade under the cards: clear over the upper half, then black
    rising smoothly to three quarters opaque at 90 % of the height."""
    n = 512
    p = Picture(n, n)
    top, full = 0.5 * n, 0.9 * n
    for y in range(n):
        t = min(1.0, max(0.0, (y + 0.5 - top) / (full - top)))
        a = round(192 * t * t * (3 - 2 * t))
        if a:
            p.rect(0, y, n, y + 1, (0, 0, 0, a))
    p.save("ui_carouselDisplay_backgroundGradient")


def warning():
    """A white triangle's outline with an exclamation mark, which the
    select tints yellow beside the note of a card that cannot start."""
    n = 128
    p = Picture(n, n)
    top, left, right = (64.0, 14.0), (8.0, 114.0), (120.0, 114.0)
    for y in range(n):
        for x in range(n):
            c = (x + 0.5, y + 0.5)
            edge = (
                _near(*c, *top, *left, 5)
                or _near(*c, *top, *right, 5)
                or _near(*c, *left, *right, 5)
            )
            mark = _near(*c, 64, 46, 64, 80, 5) or (c[0] - 64) ** 2 + (c[1] - 96) ** 2 <= 36
            if edge or mark:
                p.px[y * n + x] = WHITE
    p.save("ui_stats_warning")


def more_icon():
    """A grey disc with a plus in it, the glyph of More Options."""
    p = Picture(64, 64)
    mid = 32.0
    for y in range(64):
        for x in range(64):
            if (x + 0.5 - mid) ** 2 + (y + 0.5 - mid) ** 2 > 30 ** 2:
                continue
            ink = (22 <= x < 42 and 29 <= y < 35) or (29 <= x < 35 and 22 <= y < 42)
            p.px[y * 64 + x] = (40, 40, 40, 255) if ink else (200, 200, 200, 255)
    p.save("ui_legend_moreIcon")


def fill():
    p = Picture(64, 64)
    p.rect(0, 0, 64, 64, WHITE)
    p.save("ui_fill")


def main():
    os.makedirs(OUT, exist_ok=True)
    rows("ui_listButton_background", 672, 0.0372, 0.213)
    rows("ui_listButton_wideBackground", 1200, 0.03, 0.2114)
    legend_button()
    popup_window()
    popup_overlay()
    dialog_button()
    slider()
    arrow()
    back_icon()
    more_icon()
    carousel_button()
    card_frame()
    card_shade()
    warning()
    fill()


if __name__ == "__main__":
    main()
