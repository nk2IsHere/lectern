"""census_summary.py <census.jsonl>: per recorded frame the draw count, and
for the heaviest frame its draws by (pass, phase), with distinct pipelines,
materials, geometries, agents, textures, skinned and instanced draws.

The census is the player's MCSM_DRAW_CENSUS=<file>,<every n frames> in real
time (captures render off the display frames it arms on); the renderer
merge's M0 inventory (docs/superpowers/specs/2026-11-12-renderer-merge-design.md).
"""
import collections
import json
import sys

rows = [json.loads(line) for line in open(sys.argv[1])]
frames = sorted({r["f"] for r in rows})
per = [(f, sum(1 for r in rows if r["f"] == f)) for f in frames]
print("draws per frame:", [n for _, n in per])
f = max(per, key=lambda p: p[1])[0]
fr = [r for r in rows if r["f"] == f]
print(f"heaviest frame {f}: {len(fr)} draws")
by = collections.Counter((r["pass"], r.get("phase")) for r in fr)
for (p, ph), n in by.most_common():
    print(f"  {n:5d} {p} ({ph})")
print(
    "pipelines", len({r["pipe"] for r in fr}),
    "materials", len({r["mat"] for r in fr}),
    "geometries", len({r["geo"] for r in fr}),
    "agents", len({r["agent"] for r in fr}),
    "textures", len({v for r in fr for v in r["tex"].values()}),
    "skinned", sum(1 for r in fr if r["skinned"]),
    "instanced", sum(1 for r in fr if r["inst"] > 1),
)
