"""Writes the oracle's multiband EQ renders that dsp109_test compares with
(packages/mcsm_audio/test/fixtures/dsp109_oracle.json) from the archive of
the renders, dsp.zip.

usage: python3.14 -I dsp109_fixture.py <dsp.zip> <out.json>

Each render keeps its output at the first 32 frames and at 16 frames spread
over the rest, the left channel alone when both channels are equal. The
script first checks that each render's input is the signal the test makes
itself (an impulse, or render_dsp.py's seeded noise on both channels).
"""
import json
import struct
import sys
import zipfile

# The renders that dsp109_test reads, with their signal and length in frames.
SETS = [(1000, 0.707, 6), (100, 2.0, -12), (10000, 0.3, 12), (40, 0.707, 0),
        (660, 0.707, 0), (11000, 0.707, 0), (517.306, 0.644, -6)]
RENDERS = {f"mbeq_t{t}_s{k}": ("impulse", 12000)
           for t in range(1, 13) for k in range(len(SETS))}
RENDERS["mbeq_bus"] = ("noise:7", 48000)
RENDERS["mbeq_door"] = ("noise:7", 48000)


def wav(b):
    i = 12
    while i < len(b):
        tag, size = b[i:i + 4], struct.unpack("<I", b[i + 4:i + 8])[0]
        if tag == b"data":
            return struct.unpack(f"<{size // 4}f", b[i + 8:i + 8 + size])
        i += 8 + size + (size & 1)
    raise ValueError("no data chunk")


def lcg(seed, n):
    s, out = seed & 0xFFFFFFFF, []
    for _ in range(n):
        s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
        out.append(s / 4294967296.0 - 0.5)
    return out


def f32(v):
    return struct.unpack("<f", struct.pack("<f", v))[0]


def signal(spec, frames):
    if spec == "impulse":
        left = [1.0] + [0.0] * (frames - 1)
        right = left
    else:
        seed = int(spec.split(":")[1])
        left, right = lcg(seed, frames), lcg(seed + 1, frames)
    return [f32(v) for i in range(frames) for v in (left[i], right[i])]


def picks(frames):
    rest = range(32, frames, (frames - 32) // 16)
    return list(range(32)) + list(rest)[1:17]


def main(argv):
    z = zipfile.ZipFile(argv[0])
    out = {"source": "[ORACLE fmod109 S2's fmod64.dll 1.09.04, renders of "
                     "research/2026-11-03/s2e1/lists.py mbeq] "
                     "research/2026-11-03/s2e1/dsp109_fixture.py",
           "renders": {}}
    for name, (spec, frames) in sorted(RENDERS.items()):
        x = wav(z.read(f"{name}.in.wav"))
        if list(x) != signal(spec, frames):
            sys.exit(f"{name}: the input is not {spec} of {frames} frames.")
        o = wav(z.read(f"{name}.out.wav"))
        at = picks(frames)
        same = all(o[2 * i] == o[2 * i + 1] for i in range(frames))
        r = {"signal": spec, "frames": frames, "at": at}
        # Nine digits give a float32 back exactly.
        r["left"] = [float(f"{o[2 * i]:.9g}") for i in at]
        if not same:
            r["right"] = [float(f"{o[2 * i + 1]:.9g}") for i in at]
        out["renders"][name] = r
    rows = [f" {json.dumps(k)}: {json.dumps(v)}" for k, v in out["renders"].items()]
    with open(argv[1], "w") as f:
        f.write('{"source": %s,\n"renders": {\n%s\n}}\n'
                % (json.dumps(out["source"]), ",\n".join(rows)))


if __name__ == "__main__":
    main(sys.argv[1:])
