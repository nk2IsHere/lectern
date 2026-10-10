"""Compares mcsm_audio renders with the SP3d oracle's (the game's FMOD 1.06)
for the plan's Task 8 metrics: level difference, 50 ms RMS-envelope
correlation, spectral-centroid difference. Renders live off-repo.

usage: python3 compare.py <oracle dir> <ours dir> <case>...   (case = file stem)
"""
import sys
import numpy as np

RATE = 48000


def read(path):
    with open(path, 'rb') as f:
        data = f.read()
    fmt = int.from_bytes(data[20:22], 'little')
    ch = int.from_bytes(data[22:24], 'little')
    bits = int.from_bytes(data[34:36], 'little')
    # find the data chunk
    i = 12
    while i < len(data):
        cid, size = data[i:i + 4], int.from_bytes(data[i + 4:i + 8], 'little')
        if cid == b'data':
            raw = data[i + 8:i + 8 + size]
            break
        i += 8 + size
    if fmt == 3:
        x = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    else:
        x = np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768
    return x.reshape(-1, ch).mean(axis=1)


def align(a, b):
    """Offset of b's content in a (a = oracle, b = ours), by xcorr of 1 s."""
    on = np.argmax(np.abs(b) > 1e-4)
    ref = b[on:on + RATE]
    n = 1 << int(np.ceil(np.log2(len(a) + len(ref))))
    c = np.fft.irfft(np.fft.rfft(a, n) * np.conj(np.fft.rfft(ref, n)), n)[:len(a) - len(ref)]
    cs = np.concatenate([[0.0], np.cumsum(a ** 2)])
    e = np.sqrt(np.maximum(cs[len(ref):len(ref) + len(c)] - cs[:len(c)], 1e-20))
    c = c / (e * np.linalg.norm(ref))
    k = int(np.argmax(c))
    return k - on, float(c[k])


def env(x, w=2400):
    m = len(x) // w * w
    return np.sqrt(np.mean(x[:m].reshape(-1, w) ** 2, axis=1))


def centroid(x):
    s = np.abs(np.fft.rfft(x * np.hanning(len(x))))
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    return float(np.sum(f * s) / np.sum(s))


def main(odir, mdir, cases):
    for c in cases:
        o, m = read(f'{odir}/{c}.wav'), read(f'{mdir}/{c}.wav')
        off, corr = align(o, m)
        a = max(0, off)
        o2 = o[a:]
        m2 = m[a - off:]
        n = min(len(o2), len(m2))
        o2, m2 = o2[:n], m2[:n]
        lvl = 20 * np.log10(np.sqrt(np.mean(m2 ** 2)) / np.sqrt(np.mean(o2 ** 2)))
        eo, em = env(o2), env(m2)
        r = float(np.corrcoef(eo, em)[0, 1]) if len(eo) > 2 else float('nan')
        co, cm = centroid(o2), centroid(m2)
        print(f'{c:12s} offset {off:7d} xcorr {corr:5.2f}  level {lvl:+6.2f} dB  '
              f'env r {r:5.3f}  centroid {cm:7.0f} vs {co:7.0f} Hz ({(cm - co) / co * 100:+5.1f}%)')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3:])
