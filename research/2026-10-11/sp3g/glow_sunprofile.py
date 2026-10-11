"""The sun halo's distance profile in one of our 1920x1080 captures (raw rgb24), as
REPORT-glow.txt section 4.3 measured the footage at t=376.5: per column x in [1862, 1915],
the sun's top edge (first row from the top with B < 200), then the mean R/G excess at
d px above it over the sky, the sky being a straight line fitted to d in [40, 80].
usage: python3 -I glow_sunprofile.py <frame.rgb> [x0 x1]
Prints d, our excess R/G, the footage's and the 1080p model's (section 4.3), and the RMS
against each."""
import sys

W, H = 1920, 1080
FOOT = {1: (32.5, 28.7), 2: (27.0, 22.9), 4: (17.6, 14.3), 6: (11.0, 9.0), 8: (7.6, 7.3),
        12: (4.0, 3.9), 16: (2.9, 2.5), 24: (0.4, 0.0)}
MODEL = {1: (43.7, 38.4), 2: (32.9, 29.1), 4: (23.8, 21.2), 6: (18.3, 16.2), 8: (14.2, 12.5),
         12: (9.1, 7.9), 16: (5.9, 5.3), 24: (2.5, 2.4)}


def main():
    data = open(sys.argv[1], 'rb').read()
    x0, x1 = (int(sys.argv[2]), int(sys.argv[3])) if len(sys.argv) > 3 else (1862, 1915)

    def px(x, y):
        o = (y * W + x) * 3
        return data[o], data[o + 1], data[o + 2]

    sums = {d: [0.0, 0.0] for d in FOOT}
    n = 0
    for x in range(x0, x1 + 1):
        top = next((y for y in range(100, H) if px(x, y)[2] < 200), None)
        if top is None or top < 90:
            continue
        # The sky's straight line over d in [40, 80], per channel.
        fit = []
        for c in (0, 1):
            ds = list(range(40, 81))
            vs = [px(x, top - d)[c] for d in ds]
            md, mv = sum(ds) / len(ds), sum(vs) / len(vs)
            k = sum((a - md) * (b - mv) for a, b in zip(ds, vs)) / sum((a - md) ** 2 for a in ds)
            fit.append((k, mv - k * md))
        for d in FOOT:
            p = px(x, top - d)
            for c in (0, 1):
                k, b = fit[c]
                sums[d][c] += p[c] - (k * d + b)
        n += 1
    print('columns', n, 'x', x0, x1)
    print(' d    ours R/G        footage R/G     model@1080p R/G')
    rf = rm = 0.0
    for d in FOOT:
        r, g = sums[d][0] / n, sums[d][1] / n
        f, m = FOOT[d], MODEL[d]
        rf += (r - f[0]) ** 2 + (g - f[1]) ** 2
        rm += (r - m[0]) ** 2 + (g - m[1]) ** 2
        print('%3d   %5.1f %5.1f     %5.1f %5.1f     %5.1f %5.1f' % (d, r, g, *f, *m))
    k = 2 * len(FOOT)
    print('RMS vs footage %.2f, vs the 1080p model %.2f' % ((rf / k) ** 0.5, (rm / k) ** 0.5))


main()
