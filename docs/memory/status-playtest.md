---
name: status-playtest
description: Ep101 play-test state as of 2026-10-15 — what the 10-14/10-15 sessions fixed (commits), the open bugs and caveats, the user's pending decisions, and the unfinished C2 sim-isolate work waiting in data/work/c2-src
type: project
---

As of 2026-10-15 (branch `sp4`, HEAD c59e6c1, pushed). The user plays Ep101 with `apps/mcsm_player/tool/play.sh`, which builds HEAD only ([[feedback-agent-workflow]]), and reports bugs as F12 dumps (`data/runs/<stamp>/dumps/<n>`) or F6 frame recordings (`runs/<stamp>/frames/<n>/`).

## Unfinished: perf C2, the sim isolate (resume first)

The C2 agent was stopped at the user's request while it was verifying stages; its work was complete.
- **Where:** a scratch git clone, `data/work/c2-src`, branch `c2`, 4 commits on c59e6c1:
  - `130c3b0` C2-1a: replication primitives;
  - `902dc3d` C2-1b: the player reads the game through a GameView/SimHost boundary (one isolate);
  - `3c89bf7` C2-2: IsolateSim, the game on its own isolate (`--sim=inline|isolate`);
  - `064a555` docs.
- **Build mirror:** `data/work/mcsm-c2`. Scratch helpers (session temp, may be gone): `c2env.sh`, `stagecheck.sh` and `commit-stages.sh`. `commit-stages.sh` fetches branch `c2` and commits each stage with a pathspec, but its `base=` must be c59e6c1, not 3e06ffe.
- **Measured (its last run):**
  - TownFair 39.2 → 45.9 fps (frame 25.5 → 21.3 ms; UI tick 9.0 → 4.5 ms);
  - TownFair late 32.9 → 40.7 fps;
  - WildernessMine 92 → 118 fps; D1 87 → 115 fps.
  - `route_bench` fingerprints and captures were identical (`fp-final.log`: tf/th/run identical).
- **To finish:**
  1. Run each stage's tests and build on its own (stage 1 was mid-check).
  2. Commit stage by stage with pathspecs, not including `packages/mcsm_look/test/look_frame_test.dart`: c2-src carries HEAD's version of it, not the user's staged edit.
  3. Push, then play-test real time (input latency, panel, saves, audio clock).
- **Left for 60 fps after C2:** look constants on the sim (C2-3), particles, and a leaner paint (D2). Flutter GPU's fixed per-draw native cost (~6 µs) is the floor.

## Fixed in the 10-14/10-15 sessions (all pushed)

- **Placement:**
  - transient absolute movers (Mover +0x74) and chore enabled rules (6cb3936): floating actors, the black band, Reuben after "run";
  - D3D Mesh scale (63c805a).
- **Dialog:**
  - the wildernessMine 4-choice round (084746d; the props-less-choice exception is INFERRED from the user's memory of the original);
  - nested style moods / face emotions (d565afc);
  - controller sound volume, so QTE clone sounds no longer stack (c549f04);
  - PC platform answers and quiet Create/ResourceSetEnabled (73ce95d).
- **Look:**
  - skies: alpha modes 5/8 additive and per-camera clip planes (2458118);
  - LightEnv at the "head" joint, and lightmapped sets get no LightEnv (d9fe7ba): white Jesse, white booth;
  - FX_OcclusionFilter (0e47b70);
  - shadow consistency (04f1216) and caster slope bias (1f96923).
- **Perf:** chores (fec2837); exact skinned culling (984581b); phase D with flutter_scene vendored in `third_party/flutter_scene`, patches P1–P4 (6baef59..3e06ffe). TownFair went ~20 → ~40 fps.
- **Tools:**
  - frame recorder F6 (3a2911c);
  - play.sh builds HEAD; MCSM_BACKGROUND (2372aed);
  - background runs are silent (c59e6c1).

## Open bugs and caveats

- **Shadow flicker on characters:** never reproduced after d9fe7ba. What's left is 1-px edge jitter from the per-frame caster refit (the exe does the same) and sword texel shimmer. If the user still sees it, ask for an F6 recording.
- **Inferred rules worth re-checking:**
  - the wildernessMine choice exception contradicts the traced 0x710960 (engine-api.md);
  - style owner rejection during crafting: `use_chest_1`'s station idle blocks moods, about 126–155 s in that run;
  - a released transient Location Info keeps the world transform.
- **Known divergences, behaviour kept:**
  - non-receivers write depth 0 into the occlusion buffer;
  - blend materials of runtime agents aren't in `TtGlow.blended`;
  - the probe cache is keyed by agent name;
  - widget rebuilds during a RenderDelay hold repaint the held state;
  - fitCaster's depth floor can clip a face lying at the box top.
- **Not drawn:** normal maps and environment maps (they log a warning).
- **Failing test:** `episode_chase_data_test` (TownFairDestroyed). It is the only failure in mcsm_game.
- **Tooling gaps:**
  - `--capture` with `--route` doesn't apply the route's input; use headless `route_bench` or a real-time `--route`;
  - `gpu_bench.dart` shows analyzer type errors against flutter_scene's GPU stubs; the build is fine.
- **QTE clone chores (Dialog_TransitionToTime)** log `line_start`/`line_end`, so a clone's `line_end` could clear a subtitle early (untested).

## Waiting on the user

- `kill 33296`: a stray `./profile` from 2026-10-13 spinning a core. Not killed, because agents don't kill processes they didn't start.
- Whether to patch and build the Flutter engine (per-draw native cost) for the last ms to 60 fps.
- **The user's save store `data/saves/default`** got `_saveslot1_checkpoint10` (and store.json) at 08:56 on 10-15 from an agent's real-time run without `--saves=off`. Run snapshots are under `data/saves/snapshots/`; ask before restoring.
- **Disk:**
  - ~20 GB of agent mirrors are in `data/work/` (mcsm-face, -light, -lightenv, -main, -perf, -perf3, -rt, -shadow, -shadowfix, -sky, c2*).
  - Keep `mcsm-head`, `head-src`, and `c2-src`/`mcsm-c2` until C2 is committed.
  - Deleting the others needs the user, because the safety check blocks agent `rm -rf`.

Related: [[status-episode]], [[status-perf]], [[status-debug-tools]], [[feedback-agent-workflow]].
