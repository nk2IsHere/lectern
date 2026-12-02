"""Writes the fixture of a set of reference runs that mcsm_game's oracle
event tests replay and compare with, from the private reference folders.

usage: python3.14 -I reference_fixture.py <reference dir> <out dir> <source>

The reference dir holds one folder per run with route.jsonl (the port's
recorded route) and oracle_events.jsonl (the exe's event log of the same
drive). Per run the out dir gets:
- <run>_route.jsonl.gz: the route, its header's slice cut to the folder name;
- <run>_oracle.jsonl.gz: the exe's events of the kinds the tests compare,
  with only the fields they read (no subtitle text), and the slot's event
  log with each run of dialog node events as its count and hash;
- <run>_<file> for residuals.txt, segments.txt and segments.json.
source.json gives the source tag and the runs.
"""
import gzip
import json
import os
import sys

KINDS = {"chore_start", "chore_end", "line_start", "line_end", "sound",
         "scene_open", "scene_close", "scene_end", "lua_state", "slot_log"}
FIELDS = ["type", "frame", "t", "file", "langres", "id", "guid", "state",
          "scene", "script", "log"]
EXTRA = ["residuals.txt", "segments.txt", "segments.json"]
NODE = "Executing Dialog Node"
RUN = 256


def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def node_symbol(data):
    """The exe's `symbol: "<decimal>"` as 16 hex digits."""
    return f"{int(data.split('\"')[1]):016x}"


def compact_log(log):
    """The slot log with its events in id order and each run of up to RUN
    dialog node events as {tag, run, hash} (event_log_dump.dart)."""
    events = sorted(log["events"], key=lambda e: e["id"])
    out, nodes = [], []

    def flush():
        if nodes:
            out.append({"tag": NODE, "run": len(nodes),
                        "hash": fnv1a64(",".join(nodes).encode())})
            nodes.clear()

    for e in events:
        if e["tag"] == NODE:
            nodes.append(node_symbol(e["data"]))
            if len(nodes) == RUN:
                flush()
            continue
        flush()
        out.append({k: e[k] for k in ("id", "tag", "data") if k in e})
    flush()
    return {"active": log.get("active"), "name": log.get("name"),
            "events": out}


def oracle_lines(path):
    events = [json.loads(line) for line in open(path) if line.strip()]
    has_slot_log = any(e.get("type") == "slot_log" for e in events)
    first_end = True
    out = []
    for e in events:
        kind = e.get("type")
        if kind not in KINDS:
            continue
        keep = {k: e[k] for k in FIELDS if k in e}
        if "log" in keep:
            # The test reads the slot_log's log, else the first scene_end's
            # that has one.
            used = isinstance(keep["log"], dict) and (
                kind == "slot_log" or
                (kind == "scene_end" and first_end and not has_slot_log))
            if used and kind == "scene_end":
                first_end = False
            if used:
                keep["log"] = compact_log(keep["log"])
            else:
                del keep["log"]
        out.append(json.dumps(keep, separators=(",", ":")))
    return out


def route_lines(path, run):
    lines = open(path).read().splitlines()
    head = json.loads(lines[0])
    if "slice" in head:
        head["slice"] = os.path.basename(head["slice"].rstrip("/"))
    return [json.dumps(head, separators=(",", ":"))] + lines[1:]


def write_gz(path, lines):
    text = "\n".join(lines) + "\n"
    if "/Users/" in text or "/home/" in text:
        raise SystemExit(f"{path}: an absolute path is left")
    # mtime 0 gives the same bytes for the same content.
    with open(path, "wb") as f:
        f.write(gzip.compress(text.encode(), 9, mtime=0))


def main(argv):
    ref, out, source = argv
    os.makedirs(out, exist_ok=True)
    runs = []
    for run in sorted(os.listdir(ref)):
        d = os.path.join(ref, run)
        if not (os.path.isfile(os.path.join(d, "route.jsonl")) and
                os.path.isfile(os.path.join(d, "oracle_events.jsonl"))):
            continue
        runs.append(run)
        write_gz(os.path.join(out, f"{run}_route.jsonl.gz"),
                 route_lines(os.path.join(d, "route.jsonl"), run))
        write_gz(os.path.join(out, f"{run}_oracle.jsonl.gz"),
                 oracle_lines(os.path.join(d, "oracle_events.jsonl")))
        for name in EXTRA:
            p = os.path.join(d, name)
            if os.path.isfile(p):
                with open(p) as f, open(os.path.join(out, f"{run}_{name}"),
                                        "w") as g:
                    g.write(f.read())
    with open(os.path.join(out, "source.json"), "w") as f:
        f.write(json.dumps({"source": source, "runs": runs}, indent=1) + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
