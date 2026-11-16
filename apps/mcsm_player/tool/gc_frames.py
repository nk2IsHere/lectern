#!/usr/bin/env python3
"""gc_frames.py <profile dir> <player log> [t0 t1] [--budget=<MB a frame>] [-v]

The Dart VM's collections against the frames of a release run, over game time
t0..t1 (default: the whole run): the bytes allocated per frame, the frame gaps,
and the collections inside them by kind.

The run: the release player with `--profile=<dir>` (its frames.jsonl) and
`MCSM_DART_FLAGS=--verbose_gc`, its stderr and stdout in <player log>, e.g. the
ep201 playtest route's window:
  MCSM_DART_FLAGS=--verbose_gc <player> --background=on --slice=<ep201 slice>
    --route=<route.jsonl> --start-at=t:375 --until=430 --profile=<dir> > <log> 2>&1
  gc_frames.py <dir> <log> 400 428 --budget=0.65

Allocation is new-space use before each collection less the use after the one
before, so it needs at least two collections in the window. The GC log's clock
is fitted to the frames' (the offset where the long pauses best fall inside
long frame gaps). With --budget, exit code 1 when the bytes a frame exceed it.
"""
import bisect
import collections
import json
import sys


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('-')]
    flags = [a for a in sys.argv[1:] if a.startswith('-')]
    if len(args) not in (2, 4) or '--help' in flags:
        print(__doc__)
        return 2
    verbose = '-v' in flags
    budget = next((float(f.split('=')[1]) for f in flags if f.startswith('--budget=')), None)
    run, log = args[0], args[1]
    frames = []
    for line in open(run + '/frames.jsonl'):
        try:
            f = json.loads(line)
        except ValueError:
            continue
        if isinstance(f, dict) and 'wall' in f and 't' in f:
            frames.append((f['t'], f['wall'] / 1e6))
    t0 = float(args[2]) if len(args) == 4 else frames[0][0]
    t1 = float(args[3]) if len(args) == 4 else frames[-1][0] + 1
    # A collection: (start s, kind, pause ms, new space MB before, after).
    rows = []
    for line in open(log, errors='replace'):
        if not line.startswith('[ '):
            continue
        p = [x.strip() for x in line.strip().strip('[]').split(',')]
        try:
            rows.append((float(p[3]), p[1].replace(' ', ''), float(p[4]), float(p[5]), float(p[6])))
        except (ValueError, IndexError):
            pass
    if not rows or len(frames) < 2:
        print('gc_frames: no collections in the log, or no frames')
        return 2
    walls = [w for _, w in frames]

    def gap_at(wall):
        i = bisect.bisect_left(walls, wall)
        return ((walls[i] - walls[i - 1]) * 1000 if 0 < i < len(walls) else 0), i

    base = rows[-1][0] - walls[-1]
    long_pauses = [r for r in rows if r[2] >= 8] or rows
    best = (-1.0, base)
    for k in range(-800, 801):
        off = base + k * 0.005
        score = sum(min(r[2], gap_at(r[0] - off + r[2] / 2000)[0]) for r in long_pauses)
        if score > best[0]:
            best = (score, off)
    off = best[1]
    inside = [i for i in range(1, len(frames)) if t0 <= frames[i][0] < t1]
    if not inside:
        print('gc_frames: no frames in %.0f..%.0f' % (t0, t1))
        return 2
    gaps = sorted((walls[i] - walls[i - 1]) * 1000 for i in inside)
    n = len(gaps)
    held = collections.defaultdict(float)
    kinds = collections.defaultdict(list)
    allocated, previous, counted = 0.0, None, 0
    for r in rows:
        _, i = gap_at(r[0] - off + r[2] / 2000)
        if 0 < i < len(frames) and t0 <= frames[i][0] < t1:
            held[i] += r[2]
            kinds[r[1]].append(r)
            if r[1].startswith(('Scavenge', 'Evacuate')):
                if previous is not None:
                    allocated += max(0.0, r[3] - previous)
                counted += 1
        if r[1].startswith(('Scavenge', 'Evacuate', 'MarkSweep', 'MarkCompact')):
            previous = r[4]
    per_frame = allocated / n
    over = lambda ms: sum(1 for g in gaps if g > ms)
    with_gc = lambda ms: sum(1 for i in inside if (walls[i] - walls[i - 1]) * 1000 > ms and i in held)
    print('%d frames in %.1f s: %.2f MB a frame (%d young collections); gap p50 %.1f p90 %.1f p99 %.1f max %.1f ms; '
          'over 20 ms %d (%d with a collection), over 33 ms %d (%d)'
          % (n, walls[inside[-1]] - walls[inside[0]], per_frame, counted, gaps[n // 2], gaps[int(n * .9)],
             gaps[int(n * .99)], gaps[-1], over(20), with_gc(20), over(33), with_gc(33)))
    for kind, rs in sorted(kinds.items()):
        ms = sorted(r[2] for r in rs)
        print('  %-24s %3d  pause p50 %5.1f max %6.1f sum %6.0f ms' % (kind, len(rs), ms[len(ms) // 2], ms[-1], sum(ms)))
    if verbose:
        for r in rows:
            g, i = gap_at(r[0] - off + r[2] / 2000)
            if 0 < i < len(frames) and t0 <= frames[i][0] < t1:
                print('    t=%.2f %-22s %6.1f ms in a %5.1f ms gap, new space %.0f -> %.1f MB' % (frames[i][0], r[1], r[2], g, r[3], r[4]))
    if budget is not None:
        ok = per_frame <= budget
        print('budget %.2f MB a frame: %s' % (budget, 'OK' if ok else 'OVER'))
        return 0 if ok else 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
