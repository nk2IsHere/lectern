"""Fits the FMOD 1.09 multiband EQ's impulse responses (render_dsp.py's
mbeq_t<type>_s<set> renders) against RBJ-cookbook biquad cascades and prints
each hypothesis' worst error.

usage: python3 fit_mbeq.py <dir with the renders>
"""
import math, struct, sys
import numpy as np

FS = 48000.0
SETS = [(1000, 0.707, 6), (100, 2.0, -12), (10000, 0.3, 12), (40, 0.707, 0),
        (660, 0.707, 0), (11000, 0.707, 0), (517.306, 0.644, -6)]


def wav(path):
    d = open(path, "rb").read()
    i = 12
    while i < len(d):
        cid, size = d[i:i + 4], struct.unpack_from("<I", d, i + 4)[0]
        if cid == b"fmt ":
            ch = struct.unpack_from("<H", d, i + 10)[0]
        if cid == b"data":
            a = np.frombuffer(d[i + 8:i + 8 + size], dtype="<f4")
            return a.reshape(-1, ch)
        i += 8 + size + (size & 1)


def rbj(kind, f, q, g):
    A = 10 ** (g / 40)
    w = 2 * math.pi * f / FS
    c, s = math.cos(w), math.sin(w)
    al = s / (2 * q)
    if kind == "lp":
        b = [(1 - c) / 2, 1 - c, (1 - c) / 2]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "hp":
        b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "bp":  # constant 0 dB peak gain
        b = [al, 0, -al]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "notch":
        b = [1, -2 * c, 1]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "ap":
        b = [1 - al, -2 * c, 1 + al]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "peak":
        b = [1 + al * A, -2 * c, 1 - al * A]; a = [1 + al / A, -2 * c, 1 - al / A]
    elif kind in ("ls", "hs"):
        sq = 2 * math.sqrt(A) * al
        if kind == "ls":
            b = [A * ((A + 1) - (A - 1) * c + sq), 2 * A * ((A - 1) - (A + 1) * c),
                 A * ((A + 1) - (A - 1) * c - sq)]
            a = [(A + 1) + (A - 1) * c + sq, -2 * ((A - 1) + (A + 1) * c),
                 (A + 1) + (A - 1) * c - sq]
        else:
            b = [A * ((A + 1) + (A - 1) * c + sq), -2 * A * ((A - 1) + (A + 1) * c),
                 A * ((A + 1) + (A - 1) * c - sq)]
            a = [(A + 1) - (A - 1) * c + sq, 2 * ((A - 1) - (A + 1) * c),
                 (A + 1) - (A - 1) * c - sq]
    return [x / a[0] for x in b], [1.0, a[1] / a[0], a[2] / a[0]]


def run(stages, n):
    x = np.zeros(n); x[0] = 1.0
    for b, a in stages:
        y = np.zeros(n)
        x1 = x2 = y1 = y2 = 0.0
        for i in range(n):
            v = b[0] * x[i] + b[1] * x1 + b[2] * x2 - a[1] * y1 - a[2] * y2
            x2, x1, y2, y1 = x1, x[i], y1, v
            y[i] = v
        x = y
    return x


def fit5(h):
    """b0..b2, a1, a2 of one biquad from its first five impulse samples."""
    h0, h1, h2, h3, h4 = h[:5]
    M = np.array([[h2, h1], [h3, h2]])
    a1, a2 = np.linalg.solve(M, [-h3, -h4])
    return [h0, h1 + a1 * h0, h2 + a1 * h1 + a2 * h0], [1, a1, a2]


BW4 = [1 / (2 * math.cos(math.pi / 8)), 1 / (2 * math.cos(3 * math.pi / 8))]
BW8 = [1 / (2 * math.cos((2 * k + 1) * math.pi / 16)) for k in range(4)]


def hyps(t, f, q, g):
    base = {1: "lp", 2: "lp", 3: "lp", 4: "hp", 5: "hp", 6: "hp", 7: "ls",
            8: "hs", 9: "peak", 10: "bp", 11: "notch", 12: "ap"}[t]
    n = {1: 1, 2: 2, 3: 4, 4: 1, 5: 2, 6: 4}.get(t, 1)
    out = {}
    out["same q"] = [rbj(base, f, q, g)] * n
    if n == 2:
        out["bw q*q/0.707"] = [rbj(base, f, b * q / 0.707, g) for b in BW4]
        out["bw q*q"] = [rbj(base, f, b * q, g) for b in BW4]
        out["bw"] = [rbj(base, f, b, g) for b in BW4]
    if n == 4:
        out["bw q*q/0.707"] = [rbj(base, f, b * q / 0.707, g) for b in BW8]
        out["bw q*q"] = [rbj(base, f, b * q, g) for b in BW8]
        out["bw"] = [rbj(base, f, b, g) for b in BW8]
        out["2x bw4 q/0.707"] = [rbj(base, f, b * q / 0.707, g) for b in BW4] * 2
    if base in ("ls", "hs", "peak"):
        out["gain/2 (A=10^(g/20))"] = [rbj(base, f, q, 2 * g)] * n
    return out


def main(d):
    for t in range(1, 13):
        for k, (f, q, g) in enumerate(SETS):
            h = wav(f"{d}/mbeq_t{t}_s{k}.out.wav")
            n = 4000
            hl = h[:n, 0].astype(float)
            res = []
            for name, st in hyps(t, f, q, g).items():
                e = np.max(np.abs(run(st, n) - hl))
                res.append((e, name))
            res.sort()
            lr = np.max(np.abs(h[:, 0] - h[:, 1]))
            b, a = fit5(hl)
            print(f"t{t:2d} s{k} f={f} q={q} g={g}: best {res[0][1]} {res[0][0]:.2e}"
                  f" (next {res[1][1]} {res[1][0]:.2e})" if len(res) > 1 else
                  f"t{t:2d} s{k} f={f} q={q} g={g}: best {res[0][1]} {res[0][0]:.2e}",
                  f"L-R {lr:.1e}", "fit5" if t in (1, 4, 7, 8, 9, 10, 11, 12) else "",
                  " ".join(f"{v:.6g}" for v in b + a[1:]) if t in (1, 4, 7, 8, 9, 10, 11, 12) else "")


if __name__ == "__main__":
    main(sys.argv[1])
