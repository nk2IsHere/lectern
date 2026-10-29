#!/usr/bin/env python3
"""compare.py <vm OUT> <wine OUT> : the Wine oracle against VM 1 at the same
moments (tools/oracle/wine/parity/*.txt write the OUT dirs).

For every state dump present in both (*.json with "agents"): agents in each,
exact matches, the largest position (m) and rotation (deg) differences;
chores (name, time, contribution, priority); camera; dialog node. Then every
PNG present in both (the shots and the per-frame capture): mean absolute
difference per channel and the share of pixels differing by more than 8.
Plain Python (zlib PNG reader), no numpy/PIL.
"""
import json
import math
import os
import struct
import sys
import zlib


def load(p):
    with open(p) as f:
        v = json.load(f)
    return v[0] if isinstance(v, list) and len(v) == 1 else v


def png(path):
    """(width, height, channels, bytes) of an 8-bit RGB/RGBA PNG."""
    with open(path, "rb") as f:
        data = f.read()
    pos, idat, w = 8, b"", 0
    while pos < len(data):
        n, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if kind == b"IHDR":
            w, h, depth, ctype = struct.unpack(">IIBB", body[:10])
            ch = {2: 3, 6: 4}[ctype]
        elif kind == b"IDAT":
            idat += body
        pos += 12 + n
    raw = zlib.decompress(idat)
    stride = w * ch
    out = bytearray(h * stride)
    prev = bytearray(stride)
    for y in range(h):
        ft = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if ft == 1:
            for i in range(ch, stride):
                line[i] = (line[i] + line[i - ch]) & 255
        elif ft == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif ft == 3:
            for i in range(stride):
                left = line[i - ch] if i >= ch else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif ft == 4:
            for i in range(stride):
                a = line[i - ch] if i >= ch else 0
                b = prev[i]
                c = prev[i - ch] if i >= ch else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        out[y * stride:(y + 1) * stride] = line
        prev = line
    return w, h, ch, out


def qdeg(a, b):
    na = math.sqrt(sum(x * x for x in a)) or 1
    nb = math.sqrt(sum(x * x for x in b)) or 1
    d = abs(sum(x * y for x, y in zip(a, b))) / (na * nb)
    return math.degrees(2 * math.acos(min(1.0, d)))


def compare_state(a, b):
    ag = {x["name"]: x for x in a.get("agents", [])}
    bg = {x["name"]: x for x in b.get("agents", [])}
    both = sorted(set(ag) & set(bg))
    exact, worst = 0, []
    for n in both:
        pa, pb = ag[n].get("position"), bg[n].get("position")
        ra, rb = ag[n].get("rotation"), bg[n].get("rotation")
        if pa == pb and ra == rb and ag[n].get("hidden") == bg[n].get("hidden"):
            exact += 1
            continue
        dp = math.dist(pa, pb) if pa and pb else float("nan")
        dr = qdeg(ra, rb) if ra and rb else float("nan")
        worst.append((dp, dr, n, ag[n].get("hidden"), bg[n].get("hidden")))
    worst.sort(reverse=True)
    print("  agents: vm %d, wine %d, both %d, exactly equal %d" % (len(ag), len(bg), len(both), exact))
    only = sorted(set(ag) ^ set(bg))
    if only:
        print("  only in one: %s" % ", ".join(("vm:" if n in ag else "wine:") + n for n in only[:20]))
    for dp, dr, n, ha, hb in worst[:8]:
        print("    %-40s dpos %.6g m  drot %.6g deg%s" % (n, dp, dr, "  hidden %s/%s" % (ha, hb) if ha != hb else ""))
    # Chores can be unnamed or repeat (one per agent): pair them by
    # (name, agents, priority, length) in order.
    def key(c):
        return (c.get("name") or "", tuple(c.get("agents") or ()), c.get("priority"), c.get("length"))
    ka = sorted(a.get("chores", []), key=lambda c: (key(c), c.get("time") or 0))
    kb = sorted(b.get("chores", []), key=lambda c: (key(c), c.get("time") or 0))
    groups = {}
    for side, lst in ((0, ka), (1, kb)):
        for c in lst:
            groups.setdefault(key(c), ([], []))[side].append(c)
    same, diff = 0, []
    for k, (x, y) in sorted(groups.items(), key=lambda kv: str(kv[0])):
        for i in range(max(len(x), len(y))):
            cx = x[i] if i < len(x) else {}
            cy = y[i] if i < len(y) else {}
            if all(cx.get(f) == cy.get(f) for f in ("time", "contribution", "playing", "paused")) and cx:
                same += 1
            else:
                diff.append((k[0] or "(unnamed)", cx.get("time"), cx.get("contribution"), cy.get("time"), cy.get("contribution")))
    print("  chores: vm %d, wine %d, identical %d" % (len(ka), len(kb), same))
    for n, tx, cx, ty, cy in diff[:12]:
        print("    %-50s vm t=%s c=%s  wine t=%s c=%s" % (n, tx, cx, ty, cy))
    for k in ("camera", "bottomScene"):
        print("  %s: %s" % (k, "same (%s)" % a.get(k) if a.get(k) == b.get(k) else "vm %s / wine %s" % (a.get(k), b.get(k))))
    da, db = a.get("dialog") or {}, b.get("dialog") or {}
    print("  dialog node: %s" % ("same" if da.get("node") == db.get("node") else "vm %s / wine %s" % (da.get("node"), db.get("node"))))
    print("  game time: vm %s / wine %s, frame vm %s / wine %s" % (a.get("time"), b.get("time"), a.get("frame"), b.get("frame")))


def compare_png(pa, pb):
    wa, ha, ca, a = png(pa)
    wb, hb, cb, b = png(pb)
    if (wa, ha) != (wb, hb):
        return "size %dx%d vs %dx%d" % (wa, ha, wb, hb)
    n = wa * ha
    tot = [0, 0, 0]
    big = 0
    for i in range(n):
        d0 = abs(a[i * ca] - b[i * cb])
        d1 = abs(a[i * ca + 1] - b[i * cb + 1])
        d2 = abs(a[i * ca + 2] - b[i * cb + 2])
        tot[0] += d0
        tot[1] += d1
        tot[2] += d2
        if max(d0, d1, d2) > 8:
            big += 1
    return "mean |d| r %.2f g %.2f b %.2f, %.2f%% of pixels > 8" % (tot[0] / n, tot[1] / n, tot[2] / n, 100.0 * big / n)


def main():
    vm, wine = sys.argv[1], sys.argv[2]
    for f in sorted(os.listdir(vm)):
        p, q = os.path.join(vm, f), os.path.join(wine, f)
        if f.endswith(".json") and os.path.exists(q):
            a, b = load(p), load(q)
            if isinstance(a, dict) and "agents" in a:
                print("== %s" % f)
                compare_state(a, b)
            else:
                print("== %s: vm %s / wine %s" % (f, json.dumps(a), json.dumps(b)))
    # Shots: the same file name in both. The capture (seq/): frames are
    # named by each game's own frame number, so pair them in order and check
    # that frames.jsonl gives the same chore time for each pair.
    def walk(top):
        out = {}
        for root, _, files in os.walk(top):
            for f in files:
                # parity-<RUN> differs per oracle: group its shots as "parity"
                d = os.path.basename(root)
                d = "parity" if d.startswith("parity-") else d
                out.setdefault(d, {})[f] = os.path.join(root, f)
        return out
    a, b = walk(vm), walk(wine)
    every = int(os.environ.get("EVERY", "10"))
    for d in sorted(set(a) & set(b)):
        if d == "seq":
            fa = sorted(f for f in a[d] if f.endswith(".png"))
            fb = sorted(f for f in b[d] if f.endswith(".png"))
            meta = {}
            for side, files in (("vm", a[d]), ("wine", b[d])):
                if "frames.jsonl" in files:
                    with open(files["frames.jsonl"]) as f:
                        meta[side] = [json.loads(l) for l in f if l.strip()]
            if "vm" in meta and "wine" in meta:
                ma, mb = meta["vm"], meta["wine"]
                same = sum(1 for x, y in zip(ma, mb) if x.get("meta") == y.get("meta") and x.get("dt") == y.get("dt"))
                print("== seq: %d / %d frames, chore time and dt equal in %d pairs" % (len(fa), len(fb), same))
            for i, (x, y) in enumerate(zip(fa, fb)):
                if i % every == 0:
                    print("== seq %s ~ %s: %s" % (x, y, compare_png(a[d][x], b[d][y])))
            continue
        for f in sorted(set(a[d]) & set(b[d])):
            if f.endswith(".png"):
                print("== %s: %s" % (f, compare_png(a[d][f], b[d][f])))

if __name__ == "__main__":
    main()
