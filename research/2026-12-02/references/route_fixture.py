"""Writes the first seconds of a recorded route as a test fixture: the
header, its slice cut to the folder name, and the frames up to the time
given.

usage: python3.14 -I route_fixture.py <route.jsonl[.gz]> <seconds> <out.jsonl.gz>

The fixture of mcsm_ui_mod's ui_mod_subtitle_timer_test is the corpus's
Ep101 run A to 140 s.
"""
import gzip
import json
import os
import sys


def main(argv):
    src, until, out = argv[0], float(argv[1]), argv[2]
    raw = open(src, "rb").read()
    if src.endswith(".gz"):
        raw = gzip.decompress(raw)
    lines = raw.decode().splitlines()
    head = json.loads(lines[0])
    if "slice" in head:
        head["slice"] = os.path.basename(head["slice"].rstrip("/"))
    keep, t = [json.dumps(head, separators=(",", ":"))], 0.0
    for line in lines[1:]:
        keep.append(line)
        t += json.loads(line).get("dt", 0)
        if t > until:
            break
    text = "\n".join(keep) + "\n"
    if "/Users/" in text or "/home/" in text or "/mnt/" in text:
        raise SystemExit("an absolute path is left")
    with open(out, "wb") as f:
        f.write(gzip.compress(text.encode(), 9, mtime=0))


if __name__ == "__main__":
    main(sys.argv[1:])
