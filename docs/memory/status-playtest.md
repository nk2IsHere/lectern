---
name: status-playtest
description: Ep101 play-test state — what the 10-14/10-15 sessions fixed (commits), C2 landed, the round-2 bug agents (run 20261015-185315), open bugs and caveats, the user's pending decisions
type: project
---

As of 2026-10-15 (branch `sp4`, HEAD c59e6c1, pushed). The user plays Ep101 with `apps/mcsm_player/tool/play.sh`, which builds HEAD only ([[feedback-agent-workflow]]), and reports bugs as F12 dumps (`data/runs/<stamp>/dumps/<n>`) or F6 frame recordings (`runs/<stamp>/frames/<n>/`).

## Perf C2, the sim isolate: landed 2026-10-16

The game runs on its own isolate in real time (`--sim=isolate`, the default; `--sim=inline` is the fallback, captures stay inline). Every stage was checked on its own (suites, analyze, release build). A real-time integration test (`integration_test/realtime_isolate_test.dart`) covers F1, F12, F5, one frame of input latency and a sim crash ("The game stopped", panel still up). F12/F5 record the sim one frame after the picture shown (about 16 ms; left as is). See [[status-perf]].

## Play-test round 2 (2026-10-16): in progress

The user played Ep101 to near the end (run `data/runs/20261015-185315`, 58 F12 dumps, most cosmetic; 58 = Jesse can't walk forward). The fixes run as agents in pairs (the user's limit: 2 agents at once, to save usage), each in its own worktree of `data/work/c2-src` on a `fix-<name>` branch, with a shared brief and a two-slot lock for heavy steps. Groups: ui (10, 24, 34, 58), chore-dialog (2, 3, 5, 6, 12, 18, 20, 40, 48–56), chore-action (7, 30, 31, 33, 37–39), light (4, 8, 9, 11, 13, 14, 17, 19, 25, 45, 46), env (15, 16, 29, 34, 44, 45, 49, 52), fx (26, 47, 55, 57), audio (1, 11, 22, 35, 41, 42), then two features: preload (pre-decode audio and other assets ahead of need, freed on scene swap, memory traded for speed) and engine (the Flutter GPU patch, approved by the user on 10-16).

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

- The Flutter engine patch is approved (10-16); it needs tens of GB of disk, so the user must first delete the old agent mirrors in `data/work/`.
- **The user's save store `data/saves/default`** got `_saveslot1_checkpoint10` (and store.json) at 08:56 on 10-15 from an agent's real-time run without `--saves=off`. Run snapshots are under `data/saves/snapshots/`; ask before restoring.
- **Disk:**
  - ~20 GB of agent mirrors are in `data/work/` (mcsm-face, -light, -lightenv, -main, -perf, -perf3, -rt, -shadow, -shadowfix, -sky, c2*).
  - Keep `mcsm-head`, `head-src`, and `c2-src`/`mcsm-c2` until C2 is committed.
  - Deleting the others needs the user, because the safety check blocks agent `rm -rf`.

Related: [[status-episode]], [[status-perf]], [[status-debug-tools]], [[feedback-agent-workflow]].
