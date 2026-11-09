#!/usr/bin/env python3
"""Wall time against game time from the recap's open, for the exe and the player.

  realtime.py exe <out dir> <events.jsonl>
      the harness's frame marks (<out dir>/tr_*.json, recap-realtime.txt) and
      its event log with every frame's dt
  realtime.py player <profile dir> <run dir>
      the player's --profile frames.jsonl (each frame's wall clock) and the
      run's events.jsonl

Prints the recap's open, the disclaimer, cs_Enter_16 and the lines, each with
the game time and the wall time since the recap's open, then every frame
whose wall gap is over the 0.1 s dt clamp.
"""
import glob
import json
import sys


def keys(events):
    for e in events:
        ty = e['type']
        what = e.get('scene') or e.get('file') or e.get('text', '')[:32]
        if ty == 'line_start' or (
            ty == 'chore_start'
            and ('cs_Enter_16' in what or what == 'ui_fryingPan.chore')
        ) or (ty == 'scene_close' and ('fryingPan' in what or 'previously' in what)):
            yield e, ty, what


def exe(out, log):
    end = {}
    for f in sorted(glob.glob(out + '/tr_*.json')):
        for m in json.load(open(f)):
            if m['what'] == 'frame_end':
                end[m['frame']] = m['t']
    ev = [json.loads(l) for l in open(log)]

    def wall(n):
        while n not in end and n > 0:
            n -= 1
        return end.get(n)

    op = next(e for e in ev if e['type'] == 'scene_open'
              and e['scene'] == 'adv_previouslyOnMC201.scene')
    w0, t0 = wall(op['frame']), op['t']
    print(f"recap open: frame {op['frame']}")
    for e, ty, what in keys(ev):
        print(f"{ty:12} {what:34.34} game {e['t'] - t0:8.3f} "
              f"wall {wall(e['frame']) - w0:8.3f}")
    fr = sorted(end)
    for a, b in zip(fr, fr[1:]):
        if b == a + 1 and end[b] - end[a] > 0.1:
            print(f"long frame {b}: wall {end[b] - w0:8.3f} gap {end[b] - end[a]:.3f}")


def player(prof, run):
    fr = [json.loads(l) for l in open(prof + '/frames.jsonl')]
    ev = [json.loads(l) for l in open(run + '/events.jsonl')]

    def wall(t):
        return next((f['wall'] for f in fr if f['t'] >= t - 1e-6), None)

    op = next(e for e in ev if e['type'] == 'scene_open'
              and e['scene'] == 'adv_previouslyOnMC201.scene')
    w0, t0 = wall(op['t']), op['t']
    for e, ty, what in keys(ev):
        w = wall(e['t'])
        print(f"{ty:12} {what:34.34} game {e['t'] - t0:8.3f} "
              f"wall {(w - w0) / 1e6 if w else float('nan'):8.3f}")
    for a, b in zip(fr, fr[1:]):
        g = (b['wall'] - a['wall']) / 1e6
        if g > 0.1:
            print(f"long frame at game {a['t'] - t0:8.3f}: gap {g:.3f}, "
                  f"lost {g - (b['t'] - a['t']):.3f}")


if __name__ == '__main__':
    {'exe': exe, 'player': player}[sys.argv[1]](sys.argv[2], sys.argv[3])
