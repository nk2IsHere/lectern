"""Lens table for a slice: each lens_*.prop's default focal length and zoom range
(through the parent chain), and the camera FOV each implies under the traced rule:

  Field of View (deg) = fToFov(f) = 2*deg(atan(43.2666 / 2f))      (CameraLens.lua)
  vertical FOV (rad)  = Field of View * Field of View Scale * pi/240 (GameApp.exe 0x5f4320)

usage: python3 -I fov_lens_table.py <slice>/json/prop [symcache.pkl]
Research aid (sp3f camera FOV); output is game-derived, keep it off-repo.
"""
import glob, json, math, os, pickle, sys

DIAG = 43.26661682128906  # CameraLens.lua kImagePlaneDiagonal
SYM = {
    'Lens Definition - Default Focal Length': 'd6c1ceb1414ba8fe',
    'Lens Definition - Zoom Range': 'e50327656679f572',
}


def f_to_fov(f):
    return 2 * math.degrees(math.atan(DIAG / (2 * f)))


def vfov(fov_deg, scale=1.0):
    return math.degrees(fov_deg * scale * math.pi / 240)


def hfov(vfov_deg, aspect=16 / 9):
    return math.degrees(2 * math.atan(aspect * math.tan(math.radians(vfov_deg) / 2)))


def load(propdir, name):
    p = os.path.join(propdir, name + '.json')
    return json.load(open(p))['root'] if os.path.exists(p) else None


def lookup(propdir, root, sym, seen=()):
    for p in root['props']:
        if p['key'].get('$sym') == sym:
            return p['value']
    for par in root.get('parents', []):
        f = par.get('file')
        if f and f not in seen:
            r = load(propdir, f)
            if r is not None:
                v = lookup(propdir, r, sym, seen + (f,))
                if v is not None:
                    return v
    return None


def main():
    propdir = sys.argv[1]
    print('%-22s %8s %16s %10s %10s %10s' % ('lens', 'default', 'zoom range', 'FoV(deg)', 'vFOV', 'hFOV16:9'))
    for path in sorted(glob.glob(os.path.join(propdir, 'lens_*.prop.json'))):
        name = os.path.basename(path)[:-5]
        root = load(propdir, name)
        f = lookup(propdir, root, SYM['Lens Definition - Default Focal Length'])
        z = lookup(propdir, root, SYM['Lens Definition - Zoom Range'])
        lo, hi = z['min'], z['max']
        fc = min(max(f, lo), hi)  # InitFocalLength: RangeClamp(zoom range, default)
        fov = f_to_fov(fc)
        v = vfov(fov)
        print('%-22s %8.3f %7.2f..%-7.2f %10.4f %10.4f %10.4f' % (name, f, lo, hi, fov, v, hfov(v)))


if __name__ == '__main__':
    main()
