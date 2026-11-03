"""Solves each render's static mix matrix: every output channel (the 5.1
.raw.wav capture, or the stereo .out.wav) as a weighted sum of the input
channels (independent noise per channel), skipping the first block (start
ramps). Prints the matrix and the worst residual.

usage: python3 fit_matrix.py <dir> <name glob> [--stereo]
"""
import glob, os, sys
import numpy as np
from fit_mbeq import wav

OUT = ["FL", "FR", "C", "LFE", "SL", "SR"]


def main(d, pat, stereo):
    for p in sorted(glob.glob(os.path.join(d, pat + ".in.wav"))):
        n = os.path.basename(p)[:-7]
        i = wav(p).astype(float)
        o = wav(os.path.join(d, n + (".out.wav" if stereo else ".raw.wav"))).astype(float)
        m = min(len(i), len(o))
        skip = int(os.environ.get("SKIP", "1024"))
        i, o = i[skip:m], o[skip:m]
        M, *_ = np.linalg.lstsq(i, o, rcond=None)
        res = np.max(np.abs(i @ M - o))
        names = ["L", "R"] if stereo else OUT
        rows = "  ".join(f"{names[k]}=[{' '.join(f'{v:7.4f}' for v in M[:, k])}]"
                         for k in range(o.shape[1]))
        print(f"{n:28s} res {res:.1e}  {rows}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], "--stereo" in sys.argv)
