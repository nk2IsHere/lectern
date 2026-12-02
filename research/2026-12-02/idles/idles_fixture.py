"""Writes the oracle's frames that idles_move_nothing_data_test compares
with (packages/mcsm_game/test/fixtures/idles_move_nothing_oracle.json) from
the archive of jack_gap.txt's capture.

usage: python3.14 -I idles_fixture.py <b2.zip> <out.json>

Each frame keeps the chore's time, Jack's world position, whether he is
hidden, and his controllers as (priority, contribution, length).
"""
import json
import sys
import zipfile


def main(argv):
    z = zipfile.ZipFile(argv[0])
    frames = []
    for line in z.read("frames.jsonl").decode().splitlines():
        m = json.loads(line)["meta"]
        ctl = [[float(v) for v in c.split("/")] for c in m[6].split()]
        frames.append({"t": m[1], "pos": m[2:5], "hidden": m[5],
                       "controllers": ctl})
    out = {"source": "[ORACLE2 ep201 Map Shop, cs_hiJack_10 from 19.9 s at "
                     "1/30 s: research/2026-12-02/idles/jack_gap.txt] "
                     "research/2026-12-02/idles/idles_fixture.py",
           "frames": frames}
    rows = [" " + json.dumps(f) for f in frames]
    with open(argv[1], "w") as f:
        f.write('{"source": %s,\n"frames": [\n%s\n]}\n'
                % (json.dumps(out["source"]), ",\n".join(rows)))


if __name__ == "__main__":
    main(sys.argv[1:])
