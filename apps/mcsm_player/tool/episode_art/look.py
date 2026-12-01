"""The episode art's look: S2's key art made from the diorama's layer frames.

S2's episode pictures (`ui_carouselDisplay_imageEpisode<n>`, 1920 by 1080)
have dark surroundings in the scene's own hue around brighter, sharp
characters, a strong vignette and a line of about 1 pixel at 1080 lines
outside each character's silhouette, in a light colour of the scene's hue
[LOCAL S2's menu textures, measured]. The layer frames are the diorama with
everything, without its characters, with nothing and with its characters
alone. They give each silhouette and the parts of it that props in front
cover, around which the line is not drawn.
"""
import colorsys

import numpy as np
from PIL import Image
from scipy import ndimage

Y = np.array([0.2126, 0.7152, 0.0722], np.float32)

# The look's settings. ratio is the characters' brightness over the
# surroundings' that a darker scene is brought to, gain_min the most a
# bright scene is darkened, edge the vignette's edges against the middle.
LOOK = dict(ratio=2.2, gain_min=0.65, edge=0.5, mono=0.3, tint=0.12, sat=1.12, contrast=1.12,
            sharpen=0.7, rim=0.15, line_s=0.55, line_v=1.0, line_luma=0.6)

# The framing, as shares of the picture: the top of the heads under the top
# edge, the characters between the left edge of the title's column and the
# right edge, and the lowest visible part above the bottom edge. The page
# draws the episode's title in the left third.
HEAD_ROOM = 0.14
LEFT = 0.36
RIGHT = 0.97
FOOT = 0.97


def view_box(path):
    """Returns the box of a layer frame's 3D view, without the window's bars
    and the menu's frame line along its top and left edge.
    """
    im = Image.open(path).convert('RGB')
    a = np.asarray(im)
    cols = np.where(a.max(axis=(0, 2)) > 12)[0]
    inset = max(3, round(3 * im.size[1] / 1048))
    return cols[0] + inset, inset, cols[-1] + 1 - inset, im.size[1]


def load(path, box):
    """Returns the [box] of a layer frame as floats."""
    im = Image.open(path).convert('RGB').crop(box)
    return np.asarray(im).astype(np.float32) / 255


def _dist(a, b):
    return np.abs(a - b).max(2)


def _big(m, px):
    lab, n = ndimage.label(m)
    if n == 0:
        return m
    sizes = ndimage.sum(np.ones_like(lab), lab, range(1, n + 1))
    return np.isin(lab, [i + 1 for i, z in enumerate(sizes) if z >= px])


def masks(L):
    """Returns the whole silhouettes, the parts of them props in front
    cover and the parts that show the characters, from the layer frames [L].

    The whole silhouettes are where the solo frame differs from the empty
    one. The characters show where the full frame differs from the dark
    one, which has the same light, shadows and props in front.
    """
    s = L['full'].shape[0] / 1080
    it = lambda n: max(1, round(n * s))
    whole = _big(ndimage.binary_opening(_dist(L['solo'], L['empty']) > 0.15, iterations=1), 2000 * s * s)
    # Small holes are texels as light as the sky. A large one is the sky seen
    # between an arm and the body.
    holes = ndimage.binary_fill_holes(whole) & ~whole
    whole = whole | (holes & ~_big(holes, 300 * s * s))
    # The scene still moves a little from one frame to the next, the clouds
    # and grass more. A character shows where the dark frame differs from
    # the full one well beyond what changes between the two full frames.
    # Black hair changes little in the dark frame and much in the bright one.
    change = np.maximum(_dist(L['full'], L['dark']), _dist(L['full'], L['bright']))
    still = _dist(L['full'], L['again'])
    shows = (change > 0.06) & (change > 3 * still) & whole
    front = _big(ndimage.binary_opening(whole & ~shows, iterations=it(4)), 400 * s * s)
    # The outer edge comes from the solo frame, the characters over the
    # plain sky, which is the cleanest. The props in front cut it.
    vis = ndimage.binary_erosion(whole, iterations=1) & ~front
    vis = _big(vis, 2000 * s * s)
    return whole, front, vis


def line_colour(full, whole):
    """Returns the line's colour, the strongest hue of the scene right behind
    the characters, light and clean. Each of S2's pictures takes its line's
    colour from its scene [LOCAL S2's menu textures].
    """
    s = full.shape[0] / 1080
    band = ndimage.binary_dilation(whole, iterations=max(1, round(30 * s))) & ~whole
    px = full[band]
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


def grade(full, whole, vis, line):
    """Returns the frame in S2's look before its vignette and line."""
    s = full.shape[0] / 1080
    lum = full @ Y
    char_mean = float(lum[vis].mean())
    gain = float(np.clip(char_mean / (LOOK['ratio'] * float(lum[~whole].mean())), LOOK['gain_min'], 1.0))

    # The surroundings pulled toward the scene's hue, where only the
    # characters keep their own colours. Bright and glowing parts keep
    # theirs.
    bg = full * gain
    l = bg @ Y
    key = line * l[..., None] / max(float(line @ Y), 1e-3)
    keep = np.clip((l - 0.3) / 0.3, 0, 1)[..., None]
    bg = bg + (key - bg) * LOOK['mono'] * (1 - keep)
    l = bg @ Y
    shade = (1 - np.clip(l / 0.35, 0, 1))[..., None] * LOOK['tint']
    bg = bg * (1 - shade) + line * (l[..., None] + 0.02) / max(float(line @ Y), 1e-3) * shade

    # The characters sharpened, with more colour and contrast, and a faint
    # rim light inside the silhouette where the scene behind is bright.
    ch = full + LOOK['sharpen'] * (full - ndimage.gaussian_filter(full, (1.2 * s, 1.2 * s, 0)))
    l = ch @ Y
    ch = l[..., None] + (ch - l[..., None]) * LOOK['sat']
    ch = (ch - char_mean) * LOOK['contrast'] + char_mean
    inner = vis & ~ndimage.binary_erosion(vis, iterations=max(1, round(2 * s)))
    near = ndimage.gaussian_filter(np.where(whole, 0, lum), 6 * s) / np.maximum(
        ndimage.gaussian_filter((~whole).astype(np.float32), 6 * s), 1e-3)
    rim = ndimage.gaussian_filter(inner.astype(np.float32), s) * np.clip(near * 2.2, 0.25, 1.0) * LOOK['rim']
    ch = ch + rim[..., None] * line * 0.6

    alpha = ndimage.gaussian_filter(vis.astype(np.float32), 0.6 * s)[..., None]
    return bg * (1 - alpha) + ch * alpha


def frame(whole, vis, override=None):
    """Returns the crop (x, y, width, height) of the frame in S2's framing.

    The crop is the smallest 16 by 9 one that holds the characters between
    LEFT and RIGHT across and from HEAD_ROOM down to FOOT, inside the frame
    and not smaller than 1080 lines' worth. [override] sets the zoom and the
    middle (`zoom`, `x`, `y`, the middle as shares of the frame) where the
    automatic choice reads badly.
    """
    h, w = vis.shape
    cols = np.where(vis.sum(0) > 0)[0]
    rows = np.where(whole.any(1))[0]
    left, right = np.percentile(cols, [0.5, 99.5])
    top, bottom = rows[0], np.where(vis.any(1))[0][-1]
    cw = max((right - left) / (RIGHT - LEFT), (bottom - top) / (FOOT - HEAD_ROOM) * 16 / 9)
    zoom = min(max(w / cw, 1.0), max(1.0, h / 1080))
    if override and 'zoom' in override:
        zoom = override['zoom']
    cw = w / zoom
    ch = cw * 9 / 16
    if ch > h:
        ch, cw = h, h * 16 / 9
    x = left - LEFT * cw
    y = top - HEAD_ROOM * ch
    if override and 'x' in override:
        x = override['x'] * w - cw / 2
    if override and 'y' in override:
        y = override['y'] * h - ch / 2
    x = min(max(x, 0), w - cw)
    y = min(max(y, 0), h - ch)
    return round(x), round(y), round(cw), round(ch)


def _vignette(img, strength):
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    r = np.hypot((xx / w - 0.5) * 2, (yy / h - 0.5) * 2) / np.sqrt(2)
    return img * (1 - strength * r ** 2.2)[..., None]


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
    for v in np.arange(0.3, 0.86, 0.05):
        if _edge_ratio(_vignette(img, float(v))) <= LOOK['edge']:
            return float(v)
    return 0.85


def _resize(a, size):
    im = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
    return np.asarray(im.resize(size, Image.LANCZOS)).astype(np.float32) / 255


def _coverage(m, crop, size, s):
    """Returns the mask [m]'s coverage of each pixel at [size], from its
    [crop] smoothed by a fraction of a pixel. A contour of it is smooth
    where the mask steps along a slanted edge.
    """
    x, y, cw, ch = crop
    soft = ndimage.gaussian_filter(m[y:y + ch, x:x + cw].astype(np.float32), 0.7 * s)
    im = Image.fromarray(soft, mode='F').resize(size, Image.BOX)
    return np.asarray(im)


def _outline(cov, front, width):
    """Returns the line's coverage outside the contour of [cov] at a half,
    [width] pixels wide, drawn on a grid four times as fine and averaged
    down, and hidden next to [front].
    """
    h, w = cov.shape
    fine = np.asarray(Image.fromarray(cov.astype(np.float32), mode='F').resize((w * 4, h * 4), Image.BICUBIC)) > 0.5
    out = ndimage.distance_transform_edt(~fine) / 4
    a = ((out > 0) & (out <= width)).astype(np.float32)
    a = np.asarray(Image.fromarray(a, mode='F').resize((w, h), Image.BOX))
    block = ndimage.gaussian_filter(np.clip(front * 3, 0, 1), 1.0) > 0.05
    return a * (1 - block)


def picture(graded, whole, front, vis, crop, line, size, width=1.0):
    """Returns the art at [size] from the [crop] of the graded frame, with its
    vignette and its line drawn [width] pixels wide at that size.
    """
    x, y, cw, chh = crop
    s = cw / size[0]
    img = _resize(graded[y:y + chh, x:x + cw], size)
    img = np.clip(_vignette(img, vignette_strength(img)), 0, 1)
    cov = _coverage(vis, crop, size, s)
    f = _coverage(front, crop, size, s) > 0.3
    a = _outline(cov, f, width)[..., None]
    return img * (1 - a) + line * a


def save(a, path):
    Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)


def make(L, override=None):
    """Returns the page (1920 by 1080), the card (320 by 180) and facts of
    the layer frames [L]. The card's line is 1 pixel at its own size, so it
    reads as S2's line does on the page.
    """
    whole, front, vis = masks(L)
    line = line_colour(L['full'], whole)
    graded = grade(L['full'], whole, vis, line)
    crop = frame(whole, vis, override)
    page = picture(graded, whole, front, vis, crop, line, (1920, 1080), width=1.5)
    card = picture(graded, whole, front, vis, crop, line, (320, 180))
    facts = {'line': '#%02X%02X%02X' % tuple(int(c * 255 + 0.5) for c in line),
             'crop': crop, 'frame': [vis.shape[1], vis.shape[0]]}
    return page, card, (whole, front, vis), facts
