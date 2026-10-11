"""Test vectors for the pig-shadow fix (sp3g pig-shadow research).

From the research dump at D1 47 s and the exact CPU sim arrays (pigshadow_sim.py), prints:
 1. the orientation signs: det(main viewProj) (4x4; the sign of a projective map's Jacobian determinant),
    det(toNdc) as shipped (x-mirrored) and as fixed (fit.viewProj * F);
 2. per sample receiver on the torso front under the head (one 2560x1440 column): the Telltale-world point,
    its light depth D(P), the reference s.z = D(P) - biasDepth, the first-depth (exe) and second-depth
    (shipped) map depths at its texel, and the verdicts.
Usage: python3 -I pigshadow_vectors.py <shx json> <cam json> <sim_arrays.npy> <column x> <row0> <row1>
"""
import json, sys
import numpy as np


def m4(lst):
    return np.array(lst, dtype=np.float64).reshape(4, 4).T


def main():
    shxf, camf, arrf, col, r0, r1 = sys.argv[1:7]
    col, r0, r1 = int(col), int(r0), int(r1)
    shx = json.load(open(shxf)); cam = json.load(open(camf))
    c = next(x for x in shx['casters'] if x['agent'] == 'Reuben')
    VPm = m4(cam['viewProj']); toNdc = m4(c['toNdc']); V = m4(c['viewProj'])
    F = np.diag([1.0, 1, -1, 1]); Mx = np.diag([-1.0, 1, 1, 1])
    fixed = V @ F
    shipped = Mx @ V @ F
    print('mirror flag %s; toNdc == shipped formula: %s' % (shx['mirror'], np.allclose(toNdc, shipped if shx['mirror'] else fixed, atol=1e-5)))
    print('det(main viewProj)  %+.6g' % np.linalg.det(VPm))
    print('det(toNdc shipped)  %+.6g' % np.linalg.det(shipped))
    print('det(toNdc fixed)    %+.6g' % np.linalg.det(fixed))
    span = c['far'] - c['near']; bd = c['biasDepth']
    print('near %.6f far %.6f span %.6f biasDepth %.6f (= 0.15/span: %.6f)' % (c['near'], c['far'], span, bd, 0.15 / span))
    print('fit.viewProj (Telltale frame, rows):')
    for r in range(4):
        print('   ' + ' '.join('%+.6f' % v for v in V[r]))
    d = np.load(arrf, allow_pickle=True).item()
    w, x0, y0 = d['w'], d['x0'], d['y0']
    sel = d['sel']
    print('column x=%d (2560x1440), rows %d..%d' % (col, r0, r1))
    print('  row   P (Telltale world)              D(P)      s.z       Dfirst    Dsecond   exe  shipped')
    for r in range(r0, r1 + 1):
        i = (r - y0) * w + (col - x0)
        k = np.searchsorted(sel, i)
        if k >= len(sel) or sel[k] != i or d['mesh'][i] != 'torso':
            continue
        P = d['Pw'][i]
        D = (V @ np.r_[P, 1])[2]
        tf, tb = d['t_front'][k], d['t_back'][k]
        sl = d['slope_front'][k]
        Df = D - tf / span if np.isfinite(tf) else 1.0
        Db = D - tb / span if np.isfinite(tb) else 1.0
        sz = D - bd
        exe = sz > Df + (sl / span if np.isfinite(tf) else 0)
        shp = sz > Db
        print('  %4d  (%+.4f, %+.4f, %+.4f)  %.6f  %.6f  %.6f  %.6f  %s  %s' % (
            r, P[0], P[1], P[2], D, sz, Df, Db, 'SHAD' if exe else 'lit ', 'SHAD' if shp else 'lit '))


if __name__ == '__main__':
    main()
