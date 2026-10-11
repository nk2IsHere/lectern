"""Reference port of S1's SceneToonOutline2 (effect 11): VS 4002 (VAR_FOG; 3999 is the same without fog) and PS 4000/
4001/4003/4004/4005, plus the CPU side that fills BufferOutline (GameApp.exe 0x6a2a6f-0x6a2b22). Prints test vectors.
Conventions are the exe's: row-vector matrices (clip = [x y z 1] . VP; c0..c3 = VP rows), RH view (camera looks down -Z,
view depth d = -viewZ), D3D clip z in [0, w]. COLOR1.x = 1.0 for every mesh without slot 6 (engine default buffer
[0xdd53a8], 0x475527). No game data is read.
Usage: outline_ref.py            (prints the vectors used in REPORT-outline.txt section 5)"""
import math

def persp_rh(fovy_deg, aspect, zn, zf):
    m11 = 1.0 / math.tan(math.radians(fovy_deg) / 2)
    return [[m11 / aspect, 0, 0, 0], [0, m11, 0, 0], [0, 0, zf / (zn - zf), -1], [0, 0, zn * zf / (zn - zf), 0]]

def mul_row(v, M):  # [v] . M, v len 4
    return [sum(v[i] * M[i][j] for i in range(4)) for j in range(4)]

def buffer_outline(mat, agent=None):
    """BufferOutline as 0x6a2a7c-0x6a2b16 fills it. mat: dict(colour, invert, size, minZ, maxZ);
    agent: dict(override, colour) ("Override Toon Outline Color" +0x441, "Toon Outline Color" +0x444)."""
    sil = agent['colour'] if agent and agent.get('override') else mat['colour']
    return {'SilColor': sil, 'SilInvertColor': mat['invert'],
            'SilParams': (mat['minZ'], mat['maxZ'], mat['size'] * 0.5, 0.0)}   # w is never written

def vs4002(pos_obj, n1_obj, world_rows, VP, viewZ, aspect, sil_params, c1x=1.0, fog=(0.0, 0.0), fog_a=0.0):
    """world_rows: 3 rows of the object->world matrix (column-vector convention: wx = dot(row0.xyz, p) + row0.w).
    viewZ: sTransposeViewZ (4). Returns (clip xyzw, fog amount)."""
    wp = [sum(world_rows[r][k] * pos_obj[k] for k in range(3)) + world_rows[r][3] for r in range(3)]
    vz = sum(wp[k] * viewZ[k] for k in range(3)) + viewZ[3]
    clip = mul_row(wp + [1.0], VP)
    d = -vz
    fog_amt = min(max((d - fog[0]), 0.0) * fog[1], 1.0) * fog_a
    dc = min(max(d, sil_params[0]), sil_params[1])
    s = (max(0.606693 * aspect * dc, 0.01), max(0.606693 * dc, 0.01))
    k = sil_params[2] * c1x * 0.05
    off = (k / s[0], k / s[1])
    n = [sum(world_rows[r][k2] * n1_obj[k2] for k2 in range(3)) for r in range(3)]
    ln = math.sqrt(sum(x * x for x in n)); n = [x / ln for x in n]
    nc = [sum(n[i] * VP[i][j] for i in range(3)) for j in range(3)]       # no translation row
    l2 = math.sqrt(nc[0] ** 2 + nc[1] ** 2)
    dir2 = (nc[0] / l2, nc[1] / l2) if l2 > 0 else (0.0, 0.0)
    w = clip[3]
    out = [clip[0] + dir2[0] * off[0] * w, clip[1] + dir2[1] * off[1] * w,
           min(w, clip[2] + abs(nc[2]) * 0.001 * w), w]
    return out, fog_amt

def ps_outline(buf, exposure, fog_colour=None, fog_amt=0.0, shadow_a=None, shadow_intensity=1.0, plane=None):
    """PS 4000 (plain), 4003 (VAR_FOG), 4001/4004 (VAR_SHADOW), 4005 (VAR_COLOR_CORRECTION). Alpha out = 1."""
    c = list(buf['SilColor'][:3])
    if shadow_a is not None:   # occ = 1 - shadow.a * sMaterialShadowIntensity; lerp(invert, sil, occ)
        o = 1.0 - shadow_a * shadow_intensity
        iv = buf['SilInvertColor']
        c = [iv[i] + o * (c[i] - iv[i]) for i in range(3)]
    if plane is not None:      # 4005: c += plane.w * (lum(c) * plane.rgb - c), lum = .3/.59/.11
        lum = 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
        c = [c[i] + plane[3] * (lum * plane[i] - c[i]) for i in range(3)]
    if fog_colour is not None:
        c = [c[i] + fog_amt * (fog_colour[i] - c[i]) for i in range(3)]
    return [max(x * exposure, 0.0) for x in c] + [1.0]

def band_px(size, depth, height, c1x=1.0, minZ=2.0, maxZ=5.0):
    """Max screen offset (px, along the projected toon normal) for a viewport of `height` px."""
    dc = min(max(depth, minZ), maxZ)
    return size * 0.5 * c1x * 0.05 * (height / 2) / (0.606693 * dc)

if __name__ == '__main__':
    A = 16 / 9
    P = persp_rh(40.0, A, 0.1, 100.0)
    I3 = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]]
    VZ = (0, 0, 1, 0)          # view = identity (camera at origin, looking down -Z)
    mat08 = {'colour': (0.5, 0.5, 0.5, 1), 'invert': (0, 0, 0, 1), 'size': 0.8, 'minZ': 2.0, 'maxZ': 5.0}
    mat04 = dict(mat08, colour=(0, 0, 0, 1), size=0.4)
    print('band width px @1080 (size, depth -> px):')
    for s in (0.8, 0.4):
        print('  ', s, [(d, round(band_px(s, d, 1080), 4)) for d in (1.0, 2.0, 3.0, 3.5, 5.0, 10.0, 50.0)])
    print('band width px @2160, size 0.8, depth 10:', round(band_px(0.8, 10, 2160), 4))
    print('BufferOutline, material only:', buffer_outline(mat08))
    print('BufferOutline, override red:', buffer_outline(mat08, {'override': True, 'colour': (1, 0, 0, 1)}))
    print('BufferOutline, colour set but override false:', buffer_outline(mat08, {'override': False, 'colour': (1, 0, 0, 1)}))
    cases = [
        ('V1 x-normal, d=10 (dc=5)', mat08, (0.5, 0.0, -10.0), (1.0, 0.0, 0.0)),
        ('V2 y-normal, d=3 (dc=3)', mat08, (0.0, 0.4, -3.0), (0.0, 1.0, 0.0)),
        ('V3 tilted normal, d=1 (dc=2)', mat08, (0.2, 0.0, -1.0), (0.6, 0.0, 0.8)),
        ('V4 diagonal, off-axis, d=8, size 0.4', mat04, (2.0, 1.0, -8.0), (0.70710678, 0.70710678, 0.0)),
        ('V5 cube corner toon normal (-0.667,-0.667,0.333), d=6', mat08, (-0.5, -0.5, -6.0), (-0.667, -0.667, 0.333)),
    ]
    for name, m, p, n in cases:
        b = buffer_outline(m)
        clip0 = mul_row(list(p) + [1.0], P)
        clip, _ = vs4002(p, n, I3, P, VZ, A, b['SilParams'])
        ndc0 = [clip0[i] / clip0[3] for i in range(3)]; ndc = [clip[i] / clip[3] for i in range(3)]
        dpx = ((ndc[0] - ndc0[0]) * 960, (ndc[1] - ndc0[1]) * 540)
        print('%s\n   pos %s n %s\n   clip_in  %s\n   clip_out %s\n   NDC offset (%.7f, %.7f) dz %.7f  -> px @1920x1080 (%.4f, %.4f) |%.4f|' % (
            name, p, n, [round(x, 7) for x in clip0], [round(x, 7) for x in clip],
            ndc[0] - ndc0[0], ndc[1] - ndc0[1], ndc[2] - ndc0[2], dpx[0], dpx[1], math.hypot(*dpx)))
    # world transform + fog vector
    W = [[0, 0, 1, 1.0], [0, 1, 0, 0.5], [-1, 0, 0, -12.0]]   # 90 deg about Y, translated
    b = buffer_outline(mat08, {'override': True, 'colour': (1, 0, 0, 1)})
    clip, fa = vs4002((0.25, 0.0, 0.0), (0.0, 0.0, 1.0), W, P, VZ, A, b['SilParams'], fog=(5.0, 0.1), fog_a=0.5)
    print('V6 world-transformed vertex (obj (0.25,0,0), toon n (0,0,1), W rows %s), fog start 5 inv 0.1 a 0.5:' % W)
    print('   clip_out', [round(x, 7) for x in clip], 'fog', round(fa, 7))
    print('   PS4003 exposure 1, fog colour (0.1,0.1,0.3):', [round(x, 7) for x in ps_outline(b, 1.0, (0.1, 0.1, 0.3), fa)])
    print('   PS4004 + shadow.a 0.6, intensity 1:', [round(x, 7) for x in ps_outline(b, 1.0, (0.1, 0.1, 0.3), fa, 0.6, 1.0)])
    print('   PS4000 exposure 2:', ps_outline(b, 2.0))
    print('   PS4005 plane (1,1,1,0.5):', [round(x, 7) for x in ps_outline(b, 1.0, plane=(1, 1, 1, 0.5))])
