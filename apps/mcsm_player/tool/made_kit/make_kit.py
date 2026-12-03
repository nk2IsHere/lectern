#!/usr/bin/env python3
"""Our own UI kit for the setup before any install is found.

The release ships no game art, so the setup's first screens draw with this
kit: flat panels, rows, buttons, a slider, a toggle arrow and a back icon in
the plain style of S2's menus, drawn here shape by shape from a few colours.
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


def chevron(size, arm, d, left, mid):
    """The texels of a chevron of two strokes [d] from their lines, each
    [arm] texels long, pointing left or right, its centre of mass on [mid]
    in both axes. The strokes are drawn about the middle row and then moved
    across by whole texels until the centre of mass of their texels is
    nearest [mid]. Returns the texels and the move."""

    def ink(tip):
        end = tip + arm if left else tip - arm
        return {
            (x, y)
            for y in range(size)
            for x in range(size)
            if _near(x + 0.5, y + 0.5, tip, mid, end, mid - arm, d)
            or _near(x + 0.5, y + 0.5, tip, mid, end, mid + arm, d)
        }

    start = mid - arm / 2 if left else mid + arm / 2
    texels = ink(start)
    cx = sum(x + 0.5 for x, _ in texels) / len(texels)
    move = round(mid - cx)
    texels = {(x + move, y) for x, y in texels}
    cx = sum(x + 0.5 for x, _ in texels) / len(texels)
    cy = sum(y + 0.5 for _, y in texels) / len(texels)
    return texels, (move, cx - mid, cy - mid)


def arrow():
    """A right-pointing chevron, its centre of mass on the texture's
    middle."""
    p = Picture(64, 64)
    texels, (move, ox, oy) = chevron(64, 15.0, 1.6, False, 32.0)
    for x, y in texels:
        p.px[y * 64 + x] = WHITE
    print(f"ui_listToggle_arrow: moved {move} texels, centre of mass {ox:+.2f}, {oy:+.2f} off the middle")
    p.save("ui_listToggle_arrow")


def back_icon():
    """A grey disc with a left-pointing chevron, the chevron's centre of
    mass on the disc's centre."""
    p = Picture(64, 64)
    mid = 32.0
    texels, (move, ox, oy) = chevron(64, 11.0, 2.6, True, mid)
    for y in range(64):
        for x in range(64):
            if (x + 0.5 - mid) ** 2 + (y + 0.5 - mid) ** 2 > 30 ** 2:
                continue
            ink = (x, y) in texels
            p.px[y * 64 + x] = (40, 40, 40, 255) if ink else (200, 200, 200, 255)
    print(f"ui_legend_backIcon: moved {move} texels, centre of mass {ox:+.2f}, {oy:+.2f} off the disc's centre")
    p.save("ui_legend_backIcon")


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
    fill()


if __name__ == "__main__":
    main()
