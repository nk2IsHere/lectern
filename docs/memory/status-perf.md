---
name: status-perf
description: Performance sub-project — A (hot paths) and B (job pool + preloading) done: 25 → 60 fps median, in-play load spikes gone; TownFair chore phase 7.9 → 3.7 ms (allocation-light mixer, bound clips, byte-identical); C (sim isolate) next for headroom; how to profile without disturbing the user
type: project
---

As of 2026-10-15 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-13-performance-design.md`. Plan A: `docs/superpowers/plans/2026-10-13-perf-a-hot-paths.md`. User targets: the UI always responsive, ≥ 60 fps (16.7 ms), a job system with streaming and preloading.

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

## Phase B (job pool and preloading): done

Plan: `docs/superpowers/plans/2026-10-13-perf-b-jobs-preload.md`.

**What it added:**
- **`packages/mcsm_jobs`:** a pool of one-shot worker isolates with priorities, tokens, stats, a quiescent `idle`, and a cap on background workers.
- **`SliceIndex.prefetchChore`/`prefetchClip`:** parse on workers and fill the same caches; synchronous loads after warm-up are reported as hitches.
- **`Preloader`** (mcsm_game, opt-in `GameSession(preload:)`). Its signals:
  - S1's own `DlgPreload` (Preload.lua), which walks the node chain;
  - played and prefetched chores, which chain their nested chores and clips;
  - a budgeted background warm of the slice's dialogs.
- **The player** preloads in real time only (captures stay synchronous and byte-identical).

**Measured** (release, unattended):

| Stretch | Worst load | Gaps > 50 ms | Max gap |
|---|---|---|---|
| Free walk | 130 → 3.2 ms | 7 → 3 | 142 → 68 ms |
| Montage | ≤ 2.7 ms | 3 | 63 ms |
| D1 | (startup only) | 2 startup + 5 at the 60 s scene change | |

RSS is about 1.1 GB.

**Lesson:** worker isolates share the heap with the UI isolate (and `Isolate.spawnUri`, a separate heap, is unsupported in AOT Flutter).
- Six unthrottled parse workers caused 215 gaps over 50 ms, because their collections pause the whole group.
- Even one continuous background warm worker cost 54 gaps over 50 ms.
- So the pool is 4 workers with background limited to 1, and **there is no background warm in play** (budget 0). S1's own `DlgPreload`, plus chaining from played chores, covers play.
- After the review fixes: free walk p95 gap 20.1 ms, 9 gaps over 33 ms, 0 over 50 ms; the worst in-play load is a 16.6 ms chore hitch.
- The warm is meant for a future loading screen.

**Left for C:**
- In free walk, 9 gaps are over 33 ms; the other stretches still need measuring without the warm.
- The UI tick is about 10–11 ms p50, 12–17 ms p95, plus about 4 ms of paint, which is borderline at 16.7 ms.

## Phase C1 (GC pass): measured, closed

Plan: `docs/superpowers/plans/2026-10-13-perf-c1-gc.md`. Tools: `tools/profiler` and `tool/profile.sh` (CPU, GC pauses with heap samples, allocation; `PROFILE_TRACE` under JIT).

**Findings:**
- **The young-generation size isn't tunable.** Flutter's engine rejects `--new_gen_semi_max_size` and `--no-inline-alloc` in release, profile and debug builds (`[FATAL] switches.cc: disallowed Dart VM flag`).
- **The allocation rate is about 1 GB/s** (about 55 young collections/s × 16–32 MB).
  - The audio render isolate shares the heap and accounts for about 17 % of it.
  - The game side (chore mixer, clip sampling) is about 15 %.
  - The rest is spread across the binding, look, paint and flutter_scene.
- **GC isn't what causes the remaining frames over 33 ms:** young collections total 41 ms/s (about 0.7 ms per frame, 4 %), with max pauses young 6.2 ms, old 3.8 ms and stop-the-world 5.2 ms.

**Done:** parent walks no longer allocate a Set per lookup, and names are lowercased once. These are CPU savings only.

**Next:** C2, the sim isolate.

## TownFair chore phase (2026-10-15): done

The user's TownFair run (152 chores, a crowd of 27 fans with idle/face/eyes chores, 587 agents) spent most of the game tick in the chore phase. Profiled headless (`tool/route_bench.dart` under `dart --observe` + `tools/profiler`) and in the release player (`--profile`).

**Where it went (before):** `ChoreEngine.evaluate` was 70 % of the game tick. Per-frame allocation and lookups, not maths:
- the general mixer's stable sort (`List.sort` with a closure over `(index, entry)` records, 7.6 %) and its lists of lists, records and `weightedSum([(v, w)])` lists, also in the one-entry fast path;
- clip sampling building two key lists and a record per sample, plus a name lookup per joint (`sk.indexOf`, the layer map, `_index`, the mirror set);
- `_Layer` joints as `Map<int, List>`, `MixParts.entries()` lists, and `_finish` building two `Map<String, JointValue>` per agent per frame (rehashing) plus the name-keyed current map;
- `groupMask` rebuilt per binding per frame; the look-at host check hashing every joint name per frame;
- `SliceIndex.clip` building its `'$stem/${lowerName(anm)}'` key per call;
- outside the chores, `GameSession.choreLayer` walked every playing chore's agents with `toLowerCase` on each call, and Lua asks it through `GameScene.camera` many times a frame (10 % of the tick).

**What changed (behaviour-identical):**
- `mixParts`: `weighted1`/`weighted2` (the same float ops as `weightedSum` on one or two items, no list); live entries already in mixing order are used as they are, else a stable insertion sort (the same unique order); groups as index runs.
- `Clip.bind(skeleton)`: per clip and skeleton, each layer's joints in key order with their skeleton index, node and mirror flag; `sampleJoint`; the sampler reads key offsets (no lists).
- `_Layer.joints` is a list by joint index (presized to the skeleton); `MixParts.addEntriesTo`.
- `_finish`: the current values are a list per skeleton (names outside it kept by name, so the name → value mapping is the old map's); poses are `_JointMap` (a read-only map over the skeleton's names, joint order); an agent no layer drives reuses the state its last undriven frame made.
- Caches of immutable data: group masks (per include map and skeleton), look-at host presence, clip lookups, `ChoreData.hasAgentNamed` (the chore-layer names); `ChoreEngine.playingVersion` lets `choreLayer` cache its answer until a chore starts or stops.

**Equivalence:** `route_bench --fingerprint` hashes every agent's chore output (pose, absolute pose, properties, movers; exact bits) each frame, the runtime event log and every 5 s every live agent's world transform. Before and after are byte-identical over the user's TownFair route (60–210 s, 4,533 lines) a Wilderness route (0–369 s) and the treehouse opening (`seed`, 0–60 s). The treehouse capture (10.53 s, 40 s: frames, events, audio) is byte-identical to the same tree built with the old files. (It differs from `captures/m0b8` in the 40 s frame and one warning event before and after alike: later commits, not this change.) `test/perf_equivalence_test.dart` checks the mixer against the old code bit for bit (3,000 random entry sets, NaN weights included), bound sampling, the pose maps and the chore-layer depth bound.

**Measured** (ms, p50 / p95; player = release, `--audio=off`, unattended, the same build with and without the change):

| | Before | After |
|---|---|---|
| Player, TownFair 85–125 s (dump route): chores | 8.71 / 10.32 | 3.95 / 5.45 |
| Player, TownFair: postUpdate (Lua camera queries) | 1.34 / 2.33 | 0.69 / 0.81 |
| Player, TownFair: tick.total | 19.5 / 22.6 | 12.5 / 15.5 |
| Player, TownFair: frame gap | 57.8 / 67.1 | 50.9 / 60.9 |
| Player, Wilderness 150–190 s: chores | 2.66 / 4.60 | 1.19 / 2.58 |
| Player, Wilderness: tick.total | 10.4 / 13.2 | 8.1 / 9.9 |
| Headless TownFair 60–210 s: chores group | 7.43 / 10.23 | 2.44 / 3.91 |
| Headless Wilderness 0–369 s: chores group | 2.45 / 3.63 | 0.97 / 1.65 |
| Headless treehouse opening 0–60 s: chores group | 2.13 / 3.04 | 0.78 / 1.26 |
| `bench.dart` treehouse D1 / free walk / montage: chores p50 | 2.06 / 2.56 / 1.84 | 0.72 / 0.88 / 0.68 |

Wilderness runs in this session had bursts of ~60 ms gaps with an idle isolate (tick ≈ 9 ms, small `loop.lag`, raster < 1 ms) in both builds: frames the OS didn't deliver, not game work.

**TownFair's frame is now the render:** `paint.shadows` 22 ms (49 casters) and `paint.sceneRender` 11 ms of the ~51 ms gap. (The F1 graph's "other" group holds the paint sections.)

## Tools

- `--profile=<dir>`: writes `frames.jsonl` (each section, `load.*`, the raw `gap` and `loop.lag` per frame), `timings.jsonl` and `summary.txt`.
- `packages/mcsm_game/tool/bench.dart`: headless game phases.
- `packages/mcsm_game/tool/route_bench.dart <route.jsonl> [--from= --until= --fingerprint=<file>]`: replays a run's or dump's route headless and times the phases (`group.chores` = controllers + chores + apply, as the F1 graph groups them). `--fingerprint` writes the per-frame chore-output hash, the event log and agent placement: `cmp` two builds' files to prove an optimisation changes nothing. Build it AOT with `dart build cli -t tool/route_bench.dart` (the native Lua compiler is a code asset); `BENCH_FRAMES=<file>` lets `tools/profiler` window a `dart --observe` run on game time.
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
