"""The episode art's look: S2's key art made from the diorama's layers.

S2's episode pictures (`ui_carouselDisplay_imageEpisode<n>`, 1920 by 1080)
have dark surroundings in the scene's own hue around brighter, sharp
characters, a strong vignette and a line of about 1 pixel at 1080 lines
outside each character's silhouette, in a light colour of the scene's hue
[LOCAL S2's menu textures, measured]. The layers come from one still moment
of the diorama with alpha (diorama.LAYERS): the set with and without the
characters' shadows, the characters cut by the props in front of them and
the characters whole. The picture is the set, then the line around the whole
characters, then the characters, then the props in front of them, each
layer with its own grading.
"""
import colorsys

import numpy as np
from PIL import Image
from scipy import ndimage

Y = np.array([0.2126, 0.7152, 0.0722], np.float32)

# The look's settings. ratio is the characters' brightness over the
# surroundings' that a darker scene is brought to, gain_min the most a
# bright scene is darkened, edge the vignette's edges against the middle and
# char_vignette the share of the vignette the characters take.
LOOK = dict(ratio=2.2, gain_min=0.65, edge=0.5, mono=0.3, tint=0.12, sat=1.12, contrast=1.12,
            rim=0.15, line_s=0.55, line_v=1.0, line_luma=0.6, char_vignette=0.35)

# The coverage of a character's layer at its silhouette's edge.
EDGE = 0.5

# The framing, as shares of the picture: the top of the heads under the top
# edge, the characters between the left edge of the title's column and the
# right edge, and the lowest visible part above the bottom edge. A narrow
# group stands with its middle at MIDDLE. The page draws the episode's title
# and its text in the left 43 %. A window of 2560 by 1048 shows the middle
# 73 % of the picture's height, which the head room keeps the heads in.
HEAD_ROOM = 0.2
LEFT = 0.47
MIDDLE = 0.7
RIGHT = 0.97
FOOT = 0.97

# The most the automatic framing zooms in, as the frame's size over the
# crop's.
ZOOM_MOST = 2104 / 1080

# The page's and the card's sizes, the line's width and the reach of the
# props in front over it in their pixels, and the fineness of the line's
# grid. The card's line is thicker for its size, so it reads as S2's line
# does on the page.
PAGE = ((3840, 2160), 3.0, 2.0, 2)
CARD = ((640, 360), 2.0, 0.5, 4)


def view_box(path):
    """Returns the box of a layer frame's 3D view, without the window's bars
    and the menu's frame line along its top and left edge.
    """
    im = Image.open(path)
    a = np.asarray(im.convert('RGBA'))[..., 3]
    cols = np.where(a.max(0) > 0)[0]
    inset = max(3, round(3 * im.size[1] / 1048))
    return cols[0] + inset, inset, cols[-1] + 1 - inset, im.size[1]


def load(path, box):
    """Returns the [box] of a layer frame as floats, its colour straight and
    its alpha last.
    """
    im = Image.open(path).convert('RGBA').crop(box)
    return np.asarray(im).astype(np.float32) / 255


def _big(m, px):
    lab, n = ndimage.label(m)
    if n == 0:
        return m
    sizes = ndimage.sum(np.ones_like(lab), lab, range(1, n + 1))
    return np.isin(lab, [i + 1 for i, z in enumerate(sizes) if z >= px])


def _over(top, a, under):
    return top * a[..., None] + under * (1 - a[..., None])


def layers(L):
    """Returns the set, the characters' colour over the bare set, the
    coverage of the whole characters, of the visible characters and of the
    props in front of them, from the layer frames [L].
    """
    s = L['whole'].shape[0] / 1080
    bare = L['bare'][..., :3]
    env = _over(L['env'][..., :3], L['env'][..., 3], bare)
    whole = L['whole'][..., 3]
    vis = L['chars'][..., 3]
    chars = _over(L['chars'][..., :3], vis, bare)
    # The props in front cover the whole characters where the visible ones
    # do not show. Specks along the silhouette's edge are left out.
    front = np.clip(whole - vis, 0, 1)
    front = front * _big(ndimage.binary_opening(front > EDGE, iterations=max(1, round(s))), 40 * s * s)
    return env, chars, whole, vis, front


def line_colour(env, whole):
    """Returns the line's colour, the strongest hue of the scene right behind
    the characters, light and clean. Each of S2's pictures takes its line's
    colour from its scene [LOCAL S2's menu textures].
    """
    s = env.shape[0] / 1080
    band = ndimage.binary_dilation(whole, iterations=max(1, round(30 * s))) & ~whole
    px = env[band]
    px = px[::max(1, len(px) // 20000)]
    hsv = np.array([colorsys.rgb_to_hsv(*c) for c in px])
    hist = np.bincount((hsv[:, 0] * 36).astype(int) % 36, weights=hsv[:, 1], minlength=36)
    hist = hist + 0.5 * (np.roll(hist, 1) + np.roll(hist, -1))
    peak = (np.argmax(hist) + 0.5) / 36
    off = (hsv[:, 0] - peak + 0.5) % 1 - 0.5
    near = np.abs(off) < 0.06
    hue = (peak + float((off[near] * hsv[near, 1]).sum() / max(hsv[near, 1].sum(), 1e-6))) % 1
    rgb = np.array(colorsys.hsv_to_rgb(hue, LOOK['line_s'], LOOK['line_v']), np.float32)
    # Light enough to read on a dark scene, as S2's lines do.
    while float(rgb @ Y) < LOOK['line_luma']:
        rgb = rgb + (1 - rgb) * 0.05
    return rgb


def grade_set(env, whole_m, vis_m, chars, line):
    """Returns the set darkened and pulled toward the scene's hue. Bright and
    glowing parts keep their own colours.
    """
    lum_c = float((chars @ Y)[vis_m].mean())
    lum_e = float((env @ Y)[~whole_m].mean())
    gain = float(np.clip(lum_c / (LOOK['ratio'] * lum_e), LOOK['gain_min'], 1.0))
    bg = env * gain
    l = bg @ Y
    key = line * l[..., None] / max(float(line @ Y), 1e-3)
    keep = np.clip((l - 0.3) / 0.3, 0, 1)[..., None]
    bg = bg + (key - bg) * LOOK['mono'] * (1 - keep)
    l = bg @ Y
    shade = (1 - np.clip(l / 0.35, 0, 1))[..., None] * LOOK['tint']
    return bg * (1 - shade) + line * (l[..., None] + 0.02) / max(float(line @ Y), 1e-3) * shade


def grade_chars(chars, env, vis, whole_m, vis_m, line):
    """Returns the characters with more colour and contrast and a faint rim
    light inside the silhouette where the scene behind is bright. The frames
    are sharp, and a sharpening would ring along the texels' dark edges.
    """
    s = chars.shape[0] / 1080
    mean = float((chars @ Y)[vis_m].mean())
    ch = chars
    l = ch @ Y
    ch = l[..., None] + (ch - l[..., None]) * LOOK['sat']
    ch = (ch - mean) * LOOK['contrast'] + mean
    inner = vis_m & ~ndimage.binary_erosion(vis_m, iterations=max(1, round(2 * s)))
    lum = env @ Y
    near = ndimage.gaussian_filter(np.where(whole_m, 0, lum), 6 * s) / np.maximum(
        ndimage.gaussian_filter((~whole_m).astype(np.float32), 6 * s), 1e-3)
    rim = ndimage.gaussian_filter(inner.astype(np.float32), s) * np.clip(near * 2.2, 0.25, 1.0) * LOOK['rim']
    return ch + (rim * vis)[..., None] * line * 0.6


def frame(whole, vis, override=None):
    """Returns the crop (x, y, width, height) of the frame in S2's framing.

    The crop is the smallest 16 by 9 one that holds the characters between
    LEFT and RIGHT across, their middle at MIDDLE or right of it, and from
    HEAD_ROOM down to FOOT, inside the frame and zoomed in at most ZOOM_MOST
    times. [override] sets the zoom and the middle (`zoom`, `x`, `y`, the
    middle as shares of the frame) where the automatic choice reads badly.
    """
    h, w = vis.shape
    cols = np.where(vis.sum(0) > 0)[0]
    rows = np.where(whole.any(1))[0]
    left, right = np.percentile(cols, [0.5, 99.5])
    top, bottom = rows[0], np.where(vis.any(1))[0][-1]
    cw = max((right - left) / (RIGHT - LEFT), (bottom - top) / (FOOT - HEAD_ROOM) * 16 / 9)
    zoom = min(max(w / cw, 1.0), ZOOM_MOST)
    if override and 'zoom' in override:
        zoom = override['zoom']
    cw = w / zoom
    ch = cw * 9 / 16
    if ch > h:
        ch, cw = h, h * 16 / 9
    x = min(left - LEFT * cw, (left + right) / 2 - MIDDLE * cw)
    y = top - HEAD_ROOM * ch
    if override and 'x' in override:
        x = override['x'] * w - cw / 2
    if override and 'y' in override:
        y = override['y'] * h - ch / 2
    x = min(max(x, 0), w - cw)
    y = min(max(y, 0), h - ch)
    return round(x), round(y), round(cw), round(ch)


# The filter that takes the frame's crop down to the page's and the card's
# size.
RESIZE = Image.BOX


def _vignette(h, w, strength):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    r = np.hypot((xx / w - 0.5) * 2, (yy / h - 0.5) * 2) / np.sqrt(2)
    return 1 - strength * r ** 2.2


def _edge_ratio(img):
    l = img @ Y
    h, w = l.shape
    b = int(0.08 * h)
    edge = np.concatenate([l[:b].ravel(), l[-b:].ravel(), l[:, :b].ravel(), l[:, -b:].ravel()]).mean()
    return edge / max(float(l[h // 4:3 * h // 4, w // 4:3 * w // 4].mean()), 1e-3)


def vignette_strength(img):
    """Returns the vignette that brings [img]'s edges to about half its
    middle's brightness, as in S2's pictures.
    """
    h, w = img.shape[:2]
    for v in np.arange(0.3, 0.86, 0.05):
        if _edge_ratio(img * _vignette(h, w, float(v))[..., None]) <= LOOK['edge']:
            return float(v)
    return 0.85


def _resize(a, crop, size):
    """Returns the [crop] of [a] (colour or coverage) at [size], each pixel
    the average of the area it covers, which adds no ringing along edges.
    """
    x, y, cw, ch = crop
    a = a[y:y + ch, x:x + cw]
    if a.ndim == 2:
        return np.clip(np.asarray(Image.fromarray(a.astype(np.float32), mode='F').resize(size, RESIZE)), 0, 1)
    return np.stack([_resize(a[..., k], (0, 0, cw, ch), size) for k in range(a.shape[2])], -1)


def outline(whole, vis, crop, size, width, fine=4):
    """Returns the line's coverage at [size]: a band [width] pixels wide
    outside the contour of the coverage [whole] at EDGE, drawn on a grid
    [fine] times as fine and averaged down. The line goes only along the
    parts of the contour where the character shows in [vis], not along the
    parts a prop in front hides.
    """
    x, y, cw, ch = crop
    w, h = size
    a = whole[y:y + ch, x:x + cw]
    v = vis[y:y + ch, x:x + cw]
    # Only the box of the characters and the band around them.
    rows, cols = np.where(a > 0)
    if len(rows) == 0:
        return np.zeros((h, w), np.float32)
    k = w / cw
    pad = width + 2
    x0 = max(0, int(cols.min() * k - pad))
    x1 = min(w, int(cols.max() * k + pad) + 1)
    y0 = max(0, int(rows.min() * k - pad))
    y1 = min(h, int(rows.max() * k + pad) + 1)
    # The coverage at the fine grid's pixel centres, from the frame's.
    fx = (np.arange(x0 * fine, x1 * fine) + 0.5) / (fine * k) - 0.5
    fy = (np.arange(y0 * fine, y1 * fine) + 0.5) / (fine * k) - 0.5
    gy, gx = np.meshgrid(fy.astype(np.float32), fx.astype(np.float32), indexing='ij')
    af = ndimage.map_coordinates(a, [gy, gx], order=1, mode='nearest')
    shows = ndimage.map_coordinates(v, [gy, gx], order=1, mode='nearest') > EDGE * np.maximum(af, 1e-3)
    del gy, gx
    inside = af > EDGE
    d, (qy, qx) = ndimage.distance_transform_edt(~inside, return_indices=True)
    band = (d > 0) & (d <= width * fine) & shows[qy, qx]
    del d, qy, qx
    band = band.astype(np.float32).reshape(y1 - y0, fine, x1 - x0, fine).mean((1, 3))
    out = np.zeros((h, w), np.float32)
    out[y0:y1, x0:x1] = band
    return out


def picture(g, crop, size, width, s_out, fine):
    """Returns the art at [size] from the [crop] of the graded layers [g],
    with its vignette and its line drawn [width] pixels wide on a grid [fine]
    times as fine.
    """
    env = _resize(g['env'], crop, size)
    vis = _resize(g['vis'], crop, size)
    chars = _resize(g['chars'] * g['vis'][..., None], crop, size)
    front = _resize(g['front'], crop, size)
    h, w = size[1], size[0]
    v = _vignette(h, w, vignette_strength(_over(chars / np.maximum(vis, 1e-3)[..., None], vis, env)))
    env = env * v[..., None]
    chars = chars * (1 - LOOK['char_vignette'] * (1 - v))[..., None]
    line = outline(g['whole'], g['vis'], crop, size, width, fine)
    # The props in front cover the line next to them, never a visible
    # character.
    reach = max(1, round(width + s_out))
    cover = np.clip(ndimage.grey_dilation(front, size=(2 * reach + 1, 2 * reach + 1)), 0, 1)
    cover = ndimage.gaussian_filter(cover, 0.5) * (1 - vis)
    out = _over(np.broadcast_to(g['line'], env.shape), line, env)
    out = chars + out * (1 - vis[..., None])
    return np.clip(_over(env, cover, out), 0, 1)


def save(a, path, oxipng=False):
    """Writes the picture [a] as an 8-bit PNG, with [oxipng] compressed
    losslessly by the oxipng module at its strongest level.
    """
    Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path, optimize=True)
    if oxipng:
        import oxipng as o
        o.optimize(path, level=6, strip=o.StripChunks.safe())


def make(L, override=None):
    """Returns the page (PAGE), the card (CARD) and facts of the layer
    frames [L].
    """
    env, chars, whole, vis, front = layers(L)
    whole_m, vis_m = whole > EDGE, vis > EDGE
    line = line_colour(env, whole_m)
    g = dict(env=grade_set(env, whole_m, vis_m, chars, line), chars=grade_chars(chars, env, vis, whole_m, vis_m, line),
             whole=whole, vis=vis, front=front, line=line)
    crop = frame(whole_m, vis_m, override)
    page = picture(g, crop, *PAGE)
    card = picture(g, crop, *CARD)
    facts = {'line': '#%02X%02X%02X' % tuple(int(c * 255 + 0.5) for c in line),
             'crop': crop, 'frame': [vis.shape[1], vis.shape[0]]}
    return page, card, (whole, vis, front), facts
