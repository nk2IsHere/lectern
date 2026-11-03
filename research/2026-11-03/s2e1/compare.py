"""Compares our renders with the oracle's: aligns each pair by
cross-correlation (FMOD starts streamed sounds a few blocks late), then
prints each channel's level difference and the residual after alignment
(how far apart the samples are, relative to the oracle).

usage: python3 compare.py <oracle dir> <our dir> [name...]
"""
import os, struct, sys
import numpy as np


def wav(path):
    d = open(path, "rb").read()
    i, fmt, ch = 12, 3, 2
    while i < len(d):
        cid, size = d[i:i + 4], struct.unpack_from("<I", d, i + 4)[0]
        if cid == b"fmt ":
            fmt, ch = struct.unpack_from("<HH", d, i + 8)
            if fmt == 0xFFFE:
                fmt = 3
        if cid == b"data":
            raw = d[i + 8:i + 8 + size]
            a = (np.frombuffer(raw, "<f4") if fmt == 3
                 else np.frombuffer(raw, "<i2") / 32768.0)
            return a.reshape(-1, ch).astype(float)
        i += 8 + size + (size & 1)


def db(x):
    return 20 * np.log10(max(x, 1e-12))


def align(a, b, span=20000):
    """The lag of b behind a (frames) maximising their correlation."""
    n = min(len(a), len(b))
    x, y = a[:n, 0] + a[:n, 1], b[:n, 0] + b[:n, 1]
    best, lag = -1, 0
    m = 1
    while m < 2 * n:
        m *= 2
    fx, fy = np.fft.rfft(x, m), np.fft.rfft(y, m)
    c = np.fft.irfft(fx * np.conj(fy), m)
    for k in list(range(0, span)) + list(range(m - span, m)):
        if c[k] > best:
            best, lag = c[k], k if k < m // 2 else k - m
    return -lag


def compare(o, u):
    lag = align(o, u)
    if lag >= 0:
        u2, o2 = u[lag:], o
    else:
        o2, u2 = o[-lag:], u
    n = min(len(o2), len(u2))
    o2, u2 = o2[:n], u2[:n]
    rms = lambda x: np.sqrt(np.mean(x ** 2))
    lv = [db(rms(u2[:, c])) - db(rms(o2[:, c])) for c in range(2)]
    res = db(rms(u2 - o2)) - db(rms(o2))
    return lag, lv, res, db(rms(o2))


def main(od, ud, names):
    names = names or sorted(f[:-4] for f in os.listdir(ud) if f.endswith(".wav"))
    for n in names:
        op = os.path.join(od, n + ".wav")
        if not os.path.exists(op):
            print(f"{n:42s} no oracle render")
            continue
        lag, lv, res, lvl = compare(wav(op), wav(os.path.join(ud, n + ".wav")))
        print(f"{n:42s} oracle {lvl:6.1f} dB  ours−oracle L {lv[0]:+6.2f} R {lv[1]:+6.2f} dB"
              f"  residual {res:+6.1f} dB  lag {lag}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3:])
