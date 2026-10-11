"""FOV-axis hypotheses vs the measured footage zoom (sp3f camera FOV).

Our capture renders the lens FOV fToFov(f) as a VERTICAL angle (34.347 deg at 70 mm).
For each hypothesis about how GameApp.exe applies `Field of View`, print the footage's
predicted vertical FOV at 16:9 and the zoom s = tan(34.347/2) / tan(vfov/2) that the
footage would show relative to our capture. Then the test table for the traced rule.

usage: python3 -I fov_hypotheses.py [measured_s ...]
"""
import math, sys

DIAG = 43.26661682128906  # CameraLens.lua kImagePlaneDiagonal (36x24 mm diagonal)
ASPECT = 16 / 9


def f_to_fov(f):
    return 2 * math.degrees(math.atan(DIAG / (2 * f)))


def half_tan(deg):
    return math.tan(math.radians(deg) / 2)


def vfov_from_half_tan(t):
    return 2 * math.degrees(math.atan(t))


HYP = {
    'A vertical (current player)': lambda fov: fov,
    'B exe rule: vFOV = FoV*pi/240 rad (x0.75)': lambda fov: fov * 0.75,
    'C horizontal at 4:3, exact tan': lambda fov: vfov_from_half_tan(half_tan(fov) * 3 / 4),
    'D horizontal at 16:9': lambda fov: vfov_from_half_tan(half_tan(fov) / ASPECT),
    'E diagonal of the 16:9 frame': lambda fov: vfov_from_half_tan(half_tan(fov) * 9 / math.hypot(16, 9)),
}


def main():
    ours = f_to_fov(70.0)
    meas = [float(a) for a in sys.argv[1:]]
    print('our capture: vertical %.4f deg (70 mm rendered as vertical)\n' % ours)
    print('%-44s %5s %10s %8s' % ('hypothesis', 'lens', 'vFOV', 's'))
    for name, fn in HYP.items():
        for f in (70.0, 85.0):
            v = fn(f_to_fov(f))
            print('%-44s %3dmm %9.3f° %8.4f' % (name, f, v, half_tan(ours) / half_tan(v)))
    if meas:
        m = sum(meas) / len(meas)
        v = vfov_from_half_tan(half_tan(ours) / m)
        print('\nmeasured s: %s  mean %.4f -> footage vFOV %.3f deg, FoV (vFOV/0.75) %.3f deg, f %.2f mm'
              % (', '.join('%.4f' % x for x in meas), m, v, v / 0.75,
                 DIAG / (2 * math.tan(math.radians(v / 0.75) / 2))))
    print('\ntest values, traced rule (Field of View Scale 1, 16:9):')
    print('%8s %12s %12s %12s' % ('f (mm)', 'FoV prop', 'vFOV', 'hFOV'))
    for f in (35, 42, 46.39278030395508, 50, 61, 70, 85, 95, 100, 120):
        fov = f_to_fov(f)
        v = fov * 0.75
        h = vfov_from_half_tan(half_tan(v) * ASPECT)
        print('%8.3f %11.4f° %11.4f° %11.4f°' % (f, fov, v, h))


if __name__ == '__main__':
    main()
