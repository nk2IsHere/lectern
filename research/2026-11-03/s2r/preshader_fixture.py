"""Writes the pre-shader cases that mcsm_look's preshader_test and
mcsm_convert's preshader_glsl_test compare with
(packages/mcsm_look/test/fixtures/preshader_cases.json) from the cases
preshader_emu.py wrote (evidence/s2r/preshader/cases.json).

usage: python3.14 -I preshader_fixture.py <cases.json> <out.json> [random]

A game program's case keeps no code: its `program` is the key that the
tests find the program by in the game folder, the 64-bit FNV-1a hash of the
code, each pre-shader's four values and the input count as little-endian
int32s. A random program keeps its code. Of the random cases it keeps
`random` (default 60): first those that add an opcode or a UCRT function
the kept ones lack, then evenly spaced others. Each case's buffers start as
`init` gives (their lengths, filled with 12345.0 and -6789.0), and `buffers`
lists the [index, bits] the run left otherwise.
"""
import json
import struct
import sys

ARGS = {0x02: 4, 0x03: 8, 0x04: 12, 0x05: 16, 0x06: 1, 0x07: 1, 0x08: 1,
        0x09: 1, 0x1d: 4, 0x22: 2}
FILL = [0x4640e400, 0xc5d42800]  # 12345.0, -6789.0


def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def program_key(code, shaders, inputs):
    b = bytearray(code)
    for s in shaders:
        b += struct.pack("<4i", *s)
    b += struct.pack("<i", inputs)
    return fnv1a64(b)


def opcodes(code, offsets):
    ops = set()
    for pc in offsets:
        while pc < len(code):
            op = code[pc]
            ops.add(op)
            if op in (0x01, 0x35) or op > 0x3b:
                break
            pc += 1 + ARGS.get(op, 0)
    return ops


def features(c):
    code = bytes.fromhex(c["code"])
    return ({("op", o) for o in opcodes(code, [s[2] for s in c["shaders"]])}
            | {("fn", m[0]) for m in c["math"]})


def compact(c, game):
    init = c["init"]
    assert all(v == FILL[k] for k in (0, 1) for v in init[k])
    out = {"name": c["name"]}
    if game:
        out["program"] = program_key(bytes.fromhex(c["code"]), c["shaders"],
                                     len(c["inputs"]))
    else:
        out["code"] = c["code"]
    out.update({
        "shaders": c["shaders"], "inputs": c["inputs"], "time": c["time"],
        "init": [len(init[0]), len(init[1])], "math": c["math"],
        "buffers": [[[i, v] for i, v in enumerate(b) if v != FILL[k]]
                    for k, b in enumerate(c["buffers"])]})
    return out


def main(argv):
    doc = json.load(open(argv[0]))
    keep_random = int(argv[2]) if len(argv) > 2 else 60
    cases = doc["cases"]
    game = [c for c in cases if not c["name"].startswith("random#")]
    rand = [c for c in cases if c["name"].startswith("random#")]
    picked, seen = [], set()
    for c in rand:
        f = features(c)
        if not f <= seen:
            picked.append(c)
            seen |= f
    rest = [c for c in rand if c not in picked]
    step = max(1, len(rest) // max(1, keep_random - len(picked)))
    picked += rest[::step][:max(0, keep_random - len(picked))]
    picked.sort(key=lambda c: int(c["name"].split("#")[1]))
    out = {
        "source": "[EXE2, the material pre-shader interpreter run in unicorn: "
                  "research/2026-11-03/s2r/preshader_emu.py] "
                  "research/2026-11-03/s2r/preshader_fixture.py",
        "slice_programs": doc["slice_programs"],
        "ops": doc["ops"],
        "slice_ops": doc["slice_ops"],
        "cases": [compact(c, True) for c in game] +
                 [compact(c, False) for c in picked],
    }
    rows = ",\n".join(" " + json.dumps(c, separators=(",", ":"))
                      for c in out["cases"])
    head = {k: v for k, v in out.items() if k != "cases"}
    text = json.dumps(head)[:-1] + ',\n"cases": [\n' + rows + "\n]}\n"
    with open(argv[1], "w") as f:
        f.write(text)
    print(f"{len(game)} game cases, {len(picked)} of {len(rand)} random "
          f"cases, {len(seen)} opcodes and functions")


if __name__ == "__main__":
    main(sys.argv[1:])
