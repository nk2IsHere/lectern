"""Which faces does each shadow pass keep? (sp3g pig-shadow research)

Skins Reuben from the research dump (as pigshadow_sim.py), then for every triangle compares its
screen winding in the main camera (flutter viewProj) with its winding in the light pass (the dumped
toNdc, which is what the ShadowEncoder draws with). The main pass keeps the triangles that face the
camera (the image is right), so a triangle is KEPT by the light pass iff its light-NDC winding has the
sign the camera-facing triangles have in the main NDC (same CullMode.backFace + WindingOrder.clockwise
in both encoders). Reports, over triangles that face the light (outward normal . toward > 0), the
fraction kept: ~1 = first-depth (light-facing faces in the map), ~0 = second-depth.
Usage: python3 -I pigshadow_winding.py <rig.glb> <shx json> <cam json>
"""
import json, sys, os
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pigshadow_sim import load_glb, m4, skin


def area2(P, M):
    q = np.c_[P, np.ones(len(P))] @ M.T
    xy = q[:, :2] / q[:, 3:4]
    return xy


def main():
    glb, shxf, camf = sys.argv[1:4]
    j, meshes = load_glb(glb)
    shx = json.load(open(shxf)); cam = json.load(open(camf))
    cast = next(c for c in shx['casters'] if c['agent'] == 'Reuben')
    mats = np.stack([m4(jj['global']) @ m4(jj['ibm']) for jj in cast['skins'][0]['joints']])
    toNdc = m4(cast['toNdc']); VP = m4(cam['viewProj'])
    eye = np.array(cam['position'])
    F = np.diag([1.0, 1.0, -1.0])
    travel_f = F @ np.array(shx['direction'])          # Telltale -> flutter frame
    toward_f = -travel_f
    print('mirror flag in dump:', shx['mirror'], ' det(toNdc 3x3) %.3g  det(VP 3x3) %.3g' % (
        np.linalg.det(toNdc[:3, :3]), np.linalg.det(VP[:3, :3])))
    tot = {}
    for it in cast['items']:
        if not it['visible']:
            continue
        m = meshes[it['node'] + '.d3dmesh']
        P, N = skin(m, mats)
        idx = m['idx']
        A, B, C = P[idx[:, 0]], P[idx[:, 1]], P[idx[:, 2]]
        vn = (N[idx[:, 0]] + N[idx[:, 1]] + N[idx[:, 2]])
        gn = np.cross(B - A, C - A)
        # outward = the vertex-normal side
        out = np.sign((gn * vn).sum(1))
        def wind(M):
            a, b, c = area2(A, M), area2(B, M), area2(C, M)
            return np.sign((b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0]))
        wm, wl = wind(VP), wind(toNdc)
        cen = (A + B + C) / 3
        facing_cam = ((eye - cen) * vn).sum(1) > 0
        facing_light = (vn @ toward_f) > 0
        # sign of camera-facing triangles in the main pass (the kept sign)
        tot.setdefault('kept_sign', []).extend(wm[facing_cam & (np.abs((eye - cen) * vn).sum(1) > 0)])
        tot.setdefault('wl_light', []).extend(wl[facing_light])
        tot.setdefault('wl_away', []).extend(wl[~facing_light])
        tot.setdefault('out_consistent', []).extend(out)
    ks = np.array(tot['kept_sign']); s = np.sign(np.mean(ks))
    print('main pass: camera-facing triangles have winding sign %+d in %.1f%% of cases' % (s, 100 * np.mean(ks == s)))
    wl = np.array(tot['wl_light']); wa = np.array(tot['wl_away'])
    print('light pass (as dumped): light-FACING triangles kept %.1f%%, light-AWAY triangles kept %.1f%%' % (
        100 * np.mean(wl == s), 100 * np.mean(wa == s)))
    print('geometric normal agrees with vertex normal on %.1f%% of triangles' % (100 * np.mean(np.array(tot['out_consistent']) > 0)))
    # the same with the x mirror removed (nomirror)
    Mx = np.diag([-1.0, 1, 1, 1])


if __name__ == '__main__':
    main()
