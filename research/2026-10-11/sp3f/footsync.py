"""Pin footage time to chore time: voice-line onsets by audio cross-correlation, hard cuts by
frame luminance difference. Needs ffmpeg and numpy.

usage:
  python3 -I footsync.py voice <footage.mp4> <t0> <dur> <voice.mp3>...
      prints, per voice file, the footage time where the file's first sample lines up
      (normalised cross-correlation peak; ~0.5-0.9 = present, ~0.1 = absent).
  python3 -I footsync.py cuts <footage.mp4> <t0> <dur> [threshold=12]
      prints frame times whose mean abs luminance change (64x36 gray) exceeds threshold,
      i.e. the first frame of each hard cut.
Reads the footage and decoded voice into a temporary dir; writes nothing else.
Research aid: footage and voice are game/footage-derived, keep outputs off-repo.
"""
import os, subprocess, sys, tempfile
import numpy as np

SR = 16000


def pcm(path, t0=None, dur=None, out=None):
    cmd = ['ffmpeg', '-v', 'error', '-y']
    if t0 is not None:
        cmd += ['-ss', str(t0)]
    cmd += ['-i', path]
    if dur is not None:
        cmd += ['-t', str(dur)]
    cmd += ['-vn', '-ac', '1', '-ar', str(SR), '-f', 's16le', out]
    subprocess.run(cmd, check=True)
    return np.fromfile(out, dtype=np.int16).astype(float)


def xcorr(a, b):
    n = 1 << int(np.ceil(np.log2(len(a) + len(b))))
    c = np.fft.irfft(np.fft.rfft(a, n) * np.conj(np.fft.rfft(b, n)), n)[:len(a) - len(b) + 1]
    e = np.sqrt(np.convolve(a * a, np.ones(len(b)), 'valid')) + 1e-9
    return c / (e * np.sqrt((b * b).sum()) + 1e-9)


def voice(args):
    foot, t0, dur, files = args[0], float(args[1]), float(args[2]), args[3:]
    with tempfile.TemporaryDirectory() as d:
        f = pcm(foot, t0, dur, os.path.join(d, 'f.raw'))
        for p in files:
            v = pcm(p, out=os.path.join(d, 'v.raw'))
            c = xcorr(f, v)
            k = int(np.argmax(c))
            print(f'{os.path.basename(p)}\tlen {len(v) / SR:.3f}s\tonset {t0 + k / SR:.3f}\tcorr {c[k]:.3f}')


def cuts(args):
    foot, t0, dur = args[0], float(args[1]), float(args[2])
    thr = float(args[3]) if len(args) > 3 else 12.0
    with tempfile.TemporaryDirectory() as d:
        raw = os.path.join(d, 'l.raw')
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-ss', str(t0), '-i', foot, '-t', str(dur),
                        '-vf', 'scale=64:36,format=gray', '-f', 'rawvideo', raw], check=True)
        a = np.fromfile(raw, dtype=np.uint8).reshape(-1, 36, 64).astype(float)
    fps = 60.0
    d = np.abs(np.diff(a, axis=0)).mean(axis=(1, 2))
    for k in np.nonzero(d > thr)[0]:
        print(f'{t0 + (k + 1) / fps:.3f}\tdiff {d[k]:.1f}\tmean {a[k + 1].mean():.1f}')


if __name__ == '__main__':
    {'voice': voice, 'cuts': cuts}[sys.argv[1]](sys.argv[2:])
