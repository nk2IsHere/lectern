"""Writes the D1 baseline that mcsm_game's d1_test compares with
(packages/mcsm_game/test/fixtures/d1_baseline.json) from the accepted D1
run's event log.

usage: python3.14 -I d1_fixture.py <events.jsonl> <out.json>

It keeps the events d1_test reads: cs_treeHouse_1's start, the choices with
each choice's text as the 64-bit FNV-1a hash of its UTF-8 bytes, the pick,
the voice lines' starts and the run's end.
"""
import json
import sys

ANCHOR = "env_forestTreehouse_cs_treeHouse_1.chore"


def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def main(argv):
    rows = []
    for line in open(argv[0]):
        e = json.loads(line)
        kind = e["type"]
        if kind == "chore_start" and e.get("file") == ANCHOR:
            rows.append({"t": e["t"], "type": kind, "file": ANCHOR})
        elif kind == "choices":
            rows.append({"t": e["t"], "type": kind, "choices": [
                {"default": True} if c.get("default") else
                {"text": fnv1a64(c["text"].encode())}
                for c in e["choices"]]})
        elif kind == "choice":
            rows.append({"t": e["t"], "type": kind, "index": e["index"]})
        elif kind == "line_start":
            rows.append({"t": e["t"], "type": kind, "id": e["id"]})
        elif kind == "d1_end":
            rows.append({"t": e["t"], "type": kind})
    source = ("[LOCAL D1 accepted run, reports/3g/accept/events.jsonl] "
              "research/2026-12-02/references/d1_fixture.py")
    with open(argv[1], "w") as f:
        f.write('{"source": %s,\n"events": [\n%s\n]}\n' % (
            json.dumps(source), ",\n".join(" " + json.dumps(r) for r in rows)))


if __name__ == "__main__":
    main(sys.argv[1:])
