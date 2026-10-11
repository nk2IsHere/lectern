"""Per-column extents of the head's shadow on Reuben's torso in the exact sim (sp3g pig-shadow research).
For every 8th column of the sim crop: the head's lower edge row (first torso row), and under the exe rule
(first-depth, bias + slope) and the shipped rule (second-depth, bias): the first and last shadowed torso
rows, plus the shipped lit gap. Rows are 2560x1440 pixels.
Usage: python3 -I pigshadow_bands.py <sim_arrays.npy> <bias> <span>
"""
import sys
import numpy as np


def main():
    d = np.load(sys.argv[1], allow_pickle=True).item()
    bias, span = float(sys.argv[2]), float(sys.argv[3])
    w, h, x0, y0, sel = d['w'], d['h'], d['x0'], d['y0'], d['sel']
    tf = np.full(w * h, -np.inf); tb = np.full(w * h, -np.inf); sl = np.zeros(w * h)
    tf[sel] = d['t_front']; tb[sel] = d['t_back']; sl[sel] = d['slope_front']
    tor = d['mesh'] == 'torso'
    print('   x   torso-top  exe-shadow rows   shipped-shadow rows  shipped lit gap  exe band  shipped band')
    for c in range(0, w, 8):
        rows = [r for r in range(h) if tor[r * w + c]]
        if not rows:
            continue
        top = rows[0]
        e = [r for r in rows if tf[r * w + c] > bias + sl[r * w + c]]
        s = [r for r in rows if tb[r * w + c] > bias]
        if not e and not s:
            continue
        fmt = lambda v: ('%4d..%-4d' % (v[0] + y0, v[-1] + y0)) if v else '   -      '
        gap = (s[0] - top) if s else None
        print('%5d   %5d     %s        %s          %s          %3d        %3d' % (
            c + x0, top + y0, fmt(e), fmt(s), ('%3d px' % gap) if gap is not None else '  - ', len(e), len(s)))


if __name__ == '__main__':
    main()
