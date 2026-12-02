"""Writes the emulator's results that the mcsm_enlighten crate's
materials_emu, probes_emu and sweep_emu tests compare with
(packages/mcsm_enlighten/test/fixtures/enlighten_emu.json) from the vectors
mat_vectors.py, probe_vectors.py and sweep_vectors.py wrote.

usage: python3.14 -I emu_fixture.py <matvec dir> <probevec dir> <sweep dir> <out.json>

The tests rebuild the random inputs (portable_rng.py), so the fixture keeps:
- materials: per scene and system the round count and the 64-bit FNV-1a
  hash of each round's albedo, emissive and transparency bytes;
- probes: per scene and probe set the probe count and the hash of its SH;
- sweep: per scene the light (x y z radius), TEXELS texels of each system
  spread over those its first frame lights, and per frame and system their
  irradiance and directional bytes (base64).
"""
import base64
import json
import os
import re
import sys

TEXELS = 12


def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def spread(items, n):
    step = max(1, len(items) // n)
    return items[::step][:n]


def files(d, pattern):
    """The indices and paths of the files in d whose names match pattern
    (one integer group), in index order."""
    out = []
    for name in os.listdir(d):
        m = re.fullmatch(pattern, name)
        if m:
            out.append((int(m[1]), os.path.join(d, name)))
    return sorted(out)


def main(argv):
    mat_dir, probe_dir, sweep_dir, out_path = argv
    out = {"source": "[EXE2, Minecraft2.exe's own Enlighten code run in "
                     "unicorn on each scene's .enl: research/2026-11-03/s2h4/"
                     "mat_vectors.py, probe_vectors.py, sweep_vectors.py] "
                     "research/2026-11-03/s2h4/emu_fixture.py",
           "materials": {}, "probes": {}, "sweep": {}}
    for scene in sorted(os.listdir(mat_dir)):
        d = os.path.join(mat_dir, scene)
        systems = []
        for i, _ in files(d, r"sys(\d+)\.txt"):
            rounds = files(d, rf"sys{i}\.r(\d+)\.bin")
            systems.append([fnv1a64(open(p, "rb").read()) for _, p in rounds])
        out["materials"][scene] = systems
    for scene in sorted(os.listdir(probe_dir)):
        sets = [{"probes": len(b) // 48, "hash": fnv1a64(b)}
                for b in (open(p, "rb").read() for _, p in
                          files(os.path.join(probe_dir, scene),
                                r"emu_probe_(\d+)\.bin"))]
        if sets:
            out["probes"][scene] = sets
    for scene in sorted(os.listdir(sweep_dir)):
        d = os.path.join(sweep_dir, scene)
        light = [float(x) for x in open(os.path.join(d, "light.txt")).read().split()]
        frames, texels = [], []
        for k in range(5):
            row = []
            for i, p in files(d, rf"f{k}_sys(\d+)\.bin"):
                w = open(p, "rb").read()
                half = len(w) // 2
                if k == 0:
                    lit = [t for t in range(half // 4) if w[4 * t + 3]]
                    texels.append(spread(lit, TEXELS))
                row.append(base64.b64encode(b"".join(
                    w[4 * t:4 * t + 4] + w[half + 4 * t:half + 4 * t + 4]
                    for t in texels[i])).decode())
            frames.append(row)
        out["sweep"][scene] = {"light": light, "texels": texels,
                               "frames": frames}
    text = json.dumps(out, indent=1)
    # One line per list of numbers or strings.
    text = re.sub(r"\[\s+([^\[\]{}]*?)\s+\]",
                  lambda m: "[" + re.sub(r"\s+", " ", m[1]) + "]", text)
    with open(out_path, "w") as f:
        f.write(text + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
