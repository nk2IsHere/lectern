"""Measure the zoom between a footage frame and our capture of the same shot.

Both images show the same static camera (same pose), so the background maps by a
pure zoom about the principal point: x_f = s * x_o + t, with x in units of image
height measured from the image centre. s = tan(vfov_ours/2) / tan(vfov_footage/2).

Method: log-luminance gradient magnitude (lighting-insensitive edges of the block
textures), characters/subtitles/foreground objects masked out, masked normalized
cross-correlation (Padfield, via skimage's cross_correlate_masked) for the best
translation at each candidate s; s is swept coarse then fine.

usage (anaconda python: needs numpy, scipy, skimage, PIL):
  python -I fov_register.py <footage.png> <ours.png> <ours_vfov_deg>
      [--fmask x0,y0,x1,y1 ...] [--omask x0,y0,x1,y1 ...] [--smin 1.0 --smax 2.4]
      [--fineh 1080 --fstep 0.0005]   (fine sweep: working height and s step, +-0.012 around the coarse best)
Masks are pixel rectangles to EXCLUDE, in each image's own pixel coordinates.
Research aid (sp3f camera FOV); frames are game-derived, keep them off-repo.
"""
import math, sys
import numpy as np
from PIL import Image
from scipy import ndimage
from skimage.registration._masked_phase_cross_correlation import cross_correlate_masked

WORK_H = 540  # footage working height (px)


def load_gray(path):
    a = np.asarray(Image.open(path).convert('RGB'), dtype=np.float64) / 255.0
    return 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]


def features(g, sigma):
    l = np.log(g + 1.0 / 255.0)
    l = ndimage.gaussian_filter(l, sigma)
    return np.hypot(ndimage.sobel(l, 1), ndimage.sobel(l, 0))


def rect_mask(shape, rects, scale):
    m = np.ones(shape, dtype=bool)
    for x0, y0, x1, y1 in rects:
        m[int(y0 * scale):int(math.ceil(y1 * scale)), int(x0 * scale):int(math.ceil(x1 * scale))] = False
    return m


def parse(argv):
    opts = {'fmask': [], 'omask': [], 'smin': 1.0, 'smax': 2.4}
    pos, i = [], 0
    while i < len(argv):
        a = argv[i]
        if a in ('--fmask', '--omask'):
            i += 1
            while i < len(argv) and not argv[i].startswith('--'):
                opts[a[2:]].append(tuple(float(v) for v in argv[i].split(',')))
                i += 1
            continue
        if a in ('--smin', '--smax', '--fineh', '--fstep'):
            opts[a[2:]] = float(argv[i + 1]); i += 2; continue
        pos.append(a); i += 1
    return pos, opts


def prep_footage(F, fmask, work_h):
    k = work_h / F.shape[0]
    Fw = ndimage.zoom(F, k, order=1, grid_mode=True, mode='nearest')
    Ff = features(Fw, 1.0)
    Fm = rect_mask(Ff.shape, fmask, k)
    Ff[~Fm] = 0
    return Ff, Fm


def score(Ff, Fm, O, Omask, s, work_h):
    """Best masked NCC over translations for zoom s; returns (ncc, tx, ty)."""
    oh, ow = O.shape
    z = s * work_h / oh  # one ours px -> z working px
    H, W = int(math.ceil(oh * z)), int(math.ceil(ow * z))
    # exact centre-to-centre affine: out (r, c) -> in ((r - (H-1)/2)/z + (oh-1)/2, ...)
    off = ((oh - 1) / 2 - (H - 1) / 2 / z, (ow - 1) / 2 - (W - 1) / 2 / z)
    Oz = ndimage.affine_transform(O, (1 / z, 1 / z), offset=off, output_shape=(H, W), order=1, mode='nearest')
    Of = features(Oz, 1.0)
    Om = ndimage.affine_transform(Omask.astype(float), (1 / z, 1 / z), offset=off, output_shape=(H, W),
                                  order=0, mode='constant', cval=0.0) > 0.5
    Of[~Om] = 0
    xc = cross_correlate_masked(Ff, Of, Fm, Om, mode='full', axes=(0, 1), overlap_ratio=0.25)
    idx = np.unravel_index(np.argmax(xc), xc.shape)
    # full mode: index i <-> Of's origin at (i - (Of.shape - 1)) in Ff
    dy = idx[0] - (H - 1); dx = idx[1] - (W - 1)
    cy = dy + (H - 1) / 2.0 - (Ff.shape[0] - 1) / 2.0
    cx = dx + (W - 1) / 2.0 - (Ff.shape[1] - 1) / 2.0
    return float(xc[idx]), cx / work_h, cy / work_h


def main():
    (fpath, opath, ovfov), o = parse(sys.argv[1:])
    ovfov = float(ovfov)
    F = load_gray(fpath); O = load_gray(opath)
    Omask = rect_mask(O.shape, o['omask'], 1)
    Ff, Fm = prep_footage(F, o['fmask'], WORK_H)
    coarse = [(s, *score(Ff, Fm, O, Omask, s, WORK_H)) for s in np.arange(o['smin'], o['smax'] + 1e-9, 0.02)]
    best = max(coarse, key=lambda r: r[1])
    fh = int(o.get('fineh', F.shape[0]))
    Ff2, Fm2 = prep_footage(F, o['fmask'], fh)
    st = o.get('fstep', 0.0005)
    fine = [(s, *score(Ff2, Fm2, O, Omask, s, fh)) for s in np.arange(best[0] - 0.012, best[0] + 0.012 + 1e-9, st)]
    bestf = max(fine, key=lambda r: r[1])
    print('coarse sweep at %dpx (s, NCC, tx, ty):' % WORK_H)
    for r in coarse:
        print('  %.3f  %.4f  %+.4f %+.4f%s' % (r[0], r[1], r[2], r[3], '  <' if r is best else ''))
    print('fine sweep at %dpx:' % fh)
    for r in fine:
        print('  %.4f  %.4f  %+.4f %+.4f%s' % (r[0], r[1], r[2], r[3], '  <' if r is bestf else ''))
    s = bestf[0]
    tf = math.tan(math.radians(ovfov) / 2) / s
    print('RESULT s=%.4f NCC=%.4f t=(%+.4f,%+.4f) footage vFOV=%.3f deg (ours %.3f)'
          % (s, bestf[1], bestf[2], bestf[3], 2 * math.degrees(math.atan(tf)), ovfov))


if __name__ == '__main__':
    main()
