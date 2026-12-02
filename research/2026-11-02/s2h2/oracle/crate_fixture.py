"""Writes the oracle's Enlighten values that the mcsm_enlighten crate's
vis_oracle and input_oracle tests compare with (packages/mcsm_enlighten/
test/fixtures/enlighten_oracle.json) from the archive of session1.sh's and
session2.sh's dumps, oracle.zip.

usage: python3.14 -I crate_fixture.py <oracle.zip> <out.json>

It picks CLUSTERS clusters of each Rival Town system, spread over those the
first dumped frame lights. Per run and frame it keeps:
- each system's gathered lights as dumped (hex) and their falloff tables;
- at the picked clusters: the visibility byte of each light that has a
  dump, and the incident lighting, the input lighting, the bounce (float4s)
  and the albedo and emissive bytes (base64, 60 bytes a cluster);
- whether the system's solve job had finished at the dump (its directional
  slice not still clear), which the bounce of the next frame needs.
"""
import base64
import json
import re
import sys
import zipfile

CLUSTERS = 16
RUNS = {"A": 2, "B": 8, "C": 2, "D": 2}


def spread(items, n):
    step = max(1, len(items) // n)
    return items[::step][:n]


def main(argv):
    z = zipfile.ZipFile(argv[0])
    names = set(z.namelist())

    def read(p):
        return z.read(p) if p in names else None

    systems = 0
    while f"A/alb_f1_{systems}.bin" in names:
        systems += 1
    clusters = []
    for k in range(systems):
        inc = read(f"A/inc_f1_{k}.bin")[0x20:]
        n = len(read(f"A/alb_f1_{k}.bin")[0x20:]) // 4
        lit = [c for c in range(n) if any(inc[16 * c:16 * c + 12])]
        clusters.append(spread(lit or list(range(n)), CLUSTERS))
    out = {"source": "[ORACLE2 ep201 Rival Town: research/2026-11-02/s2h2/"
                     "oracle/session1.sh, session2.sh] research/2026-11-02/"
                     "s2h2/oracle/crate_fixture.py",
           "clusters": clusters,
           "ilb_entries": [(len(read(f"A/ilb_f1_{k}.bin")) - 0x20) // 16
                           for k in range(systems)],
           "frames": {}}
    for run, steps in RUNS.items():
        for f in range(1, steps + 1):
            fr = {"lights": [], "fall": [], "vis": [], "clusters": [],
                  "finished": []}
            for k in range(systems):
                lights, falls, vis = [], [], []
                while f"{run}/light_f{f}_{k}_{len(lights)}.bin" in names:
                    i = len(lights)
                    lights.append(read(f"{run}/light_f{f}_{k}_{i}.bin").hex())
                    t = read(f"{run}/fall_f{f}_{k}_{i}.bin")
                    falls.append(t.hex() if t else None)
                    v = read(f"{run}/vis_f{f}_{k}_{i}.bin")
                    vis.append(bytes(v[c] for c in clusters[k]).hex()
                               if v else None)
                fr["lights"].append(lights)
                fr["fall"].append(falls)
                fr["vis"].append(vis)
                inc, ilb, bb, alb, emi = (
                    read(f"{run}/{b}_f{f}_{k}.bin")[0x20:]
                    for b in ("inc", "ilb", "bb", "alb", "emi"))
                fr["clusters"].append(base64.b64encode(b"".join(
                    inc[16 * c:16 * c + 16] + ilb[16 * c:16 * c + 16] +
                    bb[16 * c:16 * c + 16] + alb[4 * c:4 * c + 4] +
                    emi[8 * c:8 * c + 8]
                    for c in clusters[k])).decode())
                w = read(f"{run}/out_f{f}_{k}.bin")
                fr["finished"].append(any(w[len(w) // 2:]))
            out["frames"][f"{run}/{f}"] = fr
    text = json.dumps(out, indent=1)
    # One line per list of numbers or strings.
    text = re.sub(r"\[\s+([^\[\]{}]*?)\s+\]",
                  lambda m: "[" + re.sub(r"\s+", " ", m[1]) + "]", text)
    with open(argv[1], "w") as f:
        f.write(text + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
