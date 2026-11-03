"""Per-channel levels of the oracle's 5.1 master captures (<name>.raw.wav):
RMS in dB of FL FR C LFE SL SR, and each channel's ratio to FL, so it shows
where Studio put a mono or stereo event in its 5.1 buses.

usage: python3 channels.py <raw.wav>...
"""
import sys
import numpy as np
from fit_mbeq import wav

NAMES = ["FL", "FR", "C", "LFE", "SL", "SR"]


def main(paths):
    for p in paths:
        a = wav(p).astype(float)
        rms = np.sqrt(np.mean(a ** 2, axis=0))
        db = [20 * np.log10(r) if r > 0 else -999 for r in rms]
        ref = rms[0] if rms[0] > 0 else 1
        print(p.split("/")[-1][:-8].ljust(40),
              " ".join(f"{n} {d:7.2f}" for n, d in zip(NAMES, db)), " |",
              " ".join(f"{r / ref:.4f}" for r in rms))


if __name__ == "__main__":
    main(sys.argv[1:])
