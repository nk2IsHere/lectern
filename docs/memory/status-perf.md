---
name: status-perf
description: Performance sub-project — phase A (hot paths) done, measured 25 → 60 fps median on the UI isolate; phases B (jobs/preload) and C (sim isolate) next; how to profile without disturbing the user
type: project
---

As of 2026-10-13 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-13-performance-design.md`. Plan A: `docs/superpowers/plans/2026-10-13-perf-a-hot-paths.md`. User targets: the UI always responsive, ≥ 60 fps (16.7 ms), a job system with streaming and preloading.

## Phase A (hot paths): done

Release build, golden route with the autopilot. "tick" is the UI isolate's game, binding and look work per frame (p50).

| Stretch | Tick before → after (ms) | Median frame gap after (ms) |
|---|---|---|
| D1 0–60 | 31.5 → 9.5 | 16.6 |
| Free walk 170–260 | 34.1 → 11.4 | 17.3 |
| Montage 380–430 | 32.0 → 9.8 | 16.5 |

What fixed it:
- **Interned property keys.** `keyOf` compiled a RegExp and hashed and hex-round-tripped the name on every lookup; that was 30 % of UI time.
- **Versioned agent looks.** `PropSet.version`/`deepVersion` let the look re-read an agent only when its properties changed.
- **Lighting reuse.** `LookFrame.beginSolve` lets each object reuse its lighting: solve 9.2 → 0.7 ms, look apply 6.3 → 1.0 ms.
- **Change-only binding:** 5.5 → 0.7 ms.
- **Slice folders listed once** (`SliceIndex._find`). A name miss used to scan thousands of files on the data drive: chore loads 105 → 12 ms.

Fidelity: the D1 capture (10.53 s, 40 s) and its event log are byte-identical to the pre-plan build.

**Left for phase B:** every remaining in-play spike over 50 ms is a lazy load: clips 43–130 ms, chores up to 17 ms, startup scripts 61 ms and scenes 88 ms. The steady state is borderline (about 20 % of frames take 20–25 ms), so phase C (sim off the UI isolate) is what gives headroom.

## Tools

- `--profile=<dir>`: writes `frames.jsonl` (each section, `load.*`, the raw `gap` and `loop.lag` per frame), `timings.jsonl` and `summary.txt`.
- `packages/mcsm_game/tool/bench.dart`: headless game phases.
- **Unattended runs** (`tool/run.sh`, which adds `--background=on`) need nothing from the user:
  - no focus, no Dock icon, no pointer warps;
  - a 1 %-alpha click-through floating window;
  - App Nap is off;
  - a watchdog forces frames when the OS stops sending them.
- **Profile in short windows** with `--start-at=t:<s> --until=<s>` (fast-forward runs at about 8× real time), not the full 430 s run. The user asked not to have to babysit long runs.

## Diagnosing a long frame gap

| Signal | Cause |
|---|---|
| `loop.lag` ≈ the gap | the isolate was busy: look at the frame's sections |
| no lag and no Flutter frame | the OS or engine stopped frames (window visibility) |
| `load.*` | a lazy load |

**Why:** the user's goal is a responsive UI and ≥ 60 fps; the play-tests were at about 25 fps with lags.

**How to apply:** measure before and after with `--profile` in short windows. Keep captures byte-identical. Phase B (`mcsm_jobs`, async assets, preloading) is next.

Related: [[status-debug-tools]], [[status-sp4f]].
