"""Writes the oracle's Enlighten values that s2_enlighten_data_test compares
with (packages/mcsm_game/test/fixtures/s2_enlighten_oracle.json) from the
archive of session1.sh's and session2.sh's dumps, oracle.zip.

usage: python3.14 -I enlighten_fixture.py <oracle.zip> <out.json>

Per run and frame it keeps:
- materials (runs A and D, frame 1): per system and buffer the size and the
  64-bit FNV-1a hash of the colour bytes of every cluster, which the test
  compares byte for byte;
- lights: each gathered light of system 0's input job, its type, position or
  direction, colour and the type's own values;
- outputs: per system TEXELS texels spread over those lit in the run's first
  dumped frame, their irradiance (RGBM) and directional bytes in base64,
  except where the dump caught the system's job still running (its
  directional slice still clear).
"""
import base64
import json
import re
import struct
import sys
import zipfile

TEXELS = 128
RUNS = {"A": 4, "B": 10, "C": 4, "D": 4}
# (buffer, bytes per cluster, colour bytes)
MATERIALS = [("alb", 4, 3), ("emi", 8, 6), ("tra", 1, 0)]


def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def f32(b, at):
    return float(f"{struct.unpack_from('<f', b, at)[0]:.9g}")


def light(b):
    kind = struct.unpack_from("<I", b, 0)[0]
    col_at = 0x30 if kind == 0 else 0x20
    out = {"kind": kind,
           "pos": [f32(b, 0x10 + 4 * c) for c in range(3)],
           "col": [f32(b, col_at + 4 * c) for c in range(3)]}
    if kind == 0:
        out["dir"] = [f32(b, 0x20 + 4 * c) for c in range(3)]
        out["spot"] = [f32(b, a) for a in (0x44, 0x48, 0x4c)]
    elif kind == 1:
        out["radius"] = f32(b, 0x34)
    return out


def main(argv):
    z = zipfile.ZipFile(argv[0])
    names = set(z.namelist())
    out = {"source": "[ORACLE2 ep201 Rival Town: research/2026-11-02/s2h2/"
                     "oracle/session1.sh, session2.sh] research/2026-11-02/"
                     "s2h2/oracle/enlighten_fixture.py",
           "texels": TEXELS, "materials": {}, "lights": {}, "outputs": {}}
    for run in ("A", "D"):
        for k in range(3):
            for name, per, colour in MATERIALS:
                p = f"{run}/{name}_f1_{k}.bin"
                if p not in names:
                    continue
                body = z.read(p)[0x20:]
                cols = b"".join(body[c * per:c * per + colour]
                                for c in range(len(body) // per))
                out["materials"][f"{run}/{name}/{k}"] = {
                    "bytes": len(body), "colours": fnv1a64(cols)}
    for run, steps in RUNS.items():
        picks = {}
        for f in range(1, steps + 1):
            ls = []
            while f"{run}/light_f{f}_0_{len(ls)}.bin" in names:
                ls.append(light(z.read(f"{run}/light_f{f}_0_{len(ls)}.bin")))
            if ls:
                out["lights"][f"{run}/{f}"] = ls
            for k in range(3):
                p = f"{run}/out_f{f}_{k}.bin"
                if p not in names:
                    continue
                w = z.read(p)
                n = len(w) // 2
                if not any(w[n:]):
                    continue
                if k not in picks:
                    lit = [i for i in range(n // 4) if w[4 * i + 3]]
                    step = max(1, len(lit) // TEXELS)
                    picks[k] = lit[::step][:TEXELS]
                at = picks[k]
                data = b"".join(w[4 * i:4 * i + 4] + w[n + 4 * i:n + 4 * i + 4]
                                for i in at)
                out["outputs"][f"{run}/{f}/{k}"] = {
                    "bytes": len(w), "at": at,
                    "data": base64.b64encode(data).decode()}
    text = json.dumps(out, indent=1)
    # One line per list of numbers.
    text = re.sub(r"\[\s+([^\[\]{}]*?)\s+\]",
                  lambda m: "[" + re.sub(r"\s+", " ", m[1]) + "]", text)
    with open(argv[1], "w") as f:
        f.write(text + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
