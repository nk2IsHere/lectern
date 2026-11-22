"""spectra.py <fmod.wav> <fmod start frame> <ours.wav> <out.png> [from s] [to s]:
two renders of one session (FMOD 1.09's from its start frame, ours from 0)
aligned by cross-correlation, then per second their level and their energy
in octave bands, printed and plotted (level over time, and the band
spectrum over the window)."""
import sys, numpy as np
from scipy.io import wavfile
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

def load(p):
    r, x = wavfile.read(p)
    x = x.astype(np.float64)
    if x.dtype.kind == "i" or np.abs(x).max() > 2:
        x /= 32768.0
    return r, x.mean(axis=1) if x.ndim == 2 else x

fa, f0, fb, out = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
t1 = float(sys.argv[5]) if len(sys.argv) > 5 else 0
t2 = float(sys.argv[6]) if len(sys.argv) > 6 else 1e9
r, a = load(fa)
_, b = load(fb)
a = np.concatenate([np.zeros(f0), a])
n = min(len(a), len(b))
a, b = a[:n], b[:n]
# Align on the window by cross-correlation (lag within ±0.2 s).
s, e = int(t1 * r), min(n, int(t2 * r))
seg = slice(s, e)
L = int(0.2 * r)
best, lag = -1, 0
for k in range(-L, L + 1, 16):
    bb = b[max(0, s + k):max(0, e + k)]
    aa = a[seg][:len(bb)]
    c = float(np.dot(aa, bb)) / (np.linalg.norm(aa) * np.linalg.norm(bb) + 1e-12)
    if c > best:
        best, lag = c, k
b = np.roll(b, -lag)
print(f"lag {lag} frames, correlation {best:.3f}")
bands = [62.5 * 2 ** i for i in range(9)]  # 62.5 Hz .. 16 kHz
def bandlevels(x):
    X = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1 / r)
    return [10 * np.log10(X[(f >= lo / 2 ** 0.5) & (f < lo * 2 ** 0.5)].sum() + 1e-20) for lo in bands]
rows = []
for t in np.arange(t1, min(t2, n / r) - 1, 1.0):
    i = int(t * r)
    A, B = a[i:i + r], b[i:i + r]
    la = 20 * np.log10(np.sqrt((A ** 2).mean()) + 1e-12)
    lb = 20 * np.log10(np.sqrt((B ** 2).mean()) + 1e-12)
    rows.append((t, la, lb, bandlevels(A), bandlevels(B)))
print("t   fmod  ours  | band diff ours-fmod (dB) " + " ".join(f"{int(x)}" for x in bands))
for t, la, lb, ba, bb in rows:
    print(f"{t:5.1f} {la:6.1f} {lb:6.1f} | " + " ".join(f"{y - x:+5.1f}" for x, y in zip(ba, bb)))
W = slice(int(t1 * r), min(n, int(t2 * r)))
BA, BB = bandlevels(a[W]), bandlevels(b[W])
print("window bands ours-fmod: " + " ".join(f"{y - x:+.1f}" for x, y in zip(BA, BB)))
fig, ax = plt.subplots(1, 2, figsize=(12, 4))
ax[0].plot([x[0] for x in rows], [x[1] for x in rows], label="FMOD 1.09")
ax[0].plot([x[0] for x in rows], [x[2] for x in rows], label="ours")
ax[0].set_xlabel("s"); ax[0].set_ylabel("dBFS (1 s RMS)"); ax[0].legend()
ax[1].semilogx(bands, BA, "o-", label="FMOD 1.09")
ax[1].semilogx(bands, BB, "o-", label="ours")
ax[1].set_xlabel("octave band (Hz)"); ax[1].set_ylabel("dB"); ax[1].legend()
fig.tight_layout(); fig.savefig(out, dpi=90)
