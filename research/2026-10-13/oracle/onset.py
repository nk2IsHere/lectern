import sys, wave, numpy as np
src = np.fromfile(sys.argv[1], dtype='<f4')
for f in sys.argv[2:]:
    w = wave.open(f); n = w.getnframes(); ch = w.getnchannels(); sr = w.getframerate()
    x = np.frombuffer(w.readframes(n), dtype='<i2').reshape(-1, ch).astype(np.float32).mean(1) / 32768
    a = np.abs(x); idx = np.nonzero(a > 1e-3)[0]
    on = idx[0] if len(idx) else -1
    # find where the source aligns: cross-correlate a 1 s window from the onset with the source
    seg = x[on:on + sr]
    best = None
    for off in range(0, min(len(src) - sr, sr // 2), 16):
        s = src[off:off + sr]
        c = float(np.dot(seg, s) / (np.linalg.norm(seg) * np.linalg.norm(s) + 1e-12))
        if best is None or c > best[0]: best = (c, off)
    # refine
    c0, o0 = best
    for off in range(max(0, o0 - 16), o0 + 17):
        s = src[off:off + sr]; c = float(np.dot(seg, s) / (np.linalg.norm(seg) * np.linalg.norm(s) + 1e-12))
        if c > best[0]: best = (c, off)
    srcon = np.nonzero(np.abs(src) > 1e-3)[0][0]
    print(f'{f}: frames={n} onset={on} ({on/sr:.4f} s)  source offset at onset={best[1]} (r={best[0]:.3f}); source first audible sample={srcon}')
