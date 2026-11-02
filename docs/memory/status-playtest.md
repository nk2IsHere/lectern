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
  - `--capture` with `--route` applies the route's frames, and captures take `--start-at` (2026-10-16, fix-replay; [[status-debug-tools]]);
  - `gpu_bench.dart` shows analyzer type errors against flutter_scene's GPU stubs; the build is fine.
- **QTE clone chores (Dialog_TransitionToTime)** log `line_start`/`line_end`, so a clone's `line_end` could clear a subtitle early (untested).

## Milestone (2026-10-16)

The user played Ep101 to its end on sp4 (run `data/runs/20261016-105005`): TheEnd through the treehouse, the town fair, the wither scene, the Nether and the temple hub to `adv_nextTimeOnMC101`. Performance is "quite good"; what's left is hitches at chore and camera changes. The user asked to preload predictively (all branches of the current dialog node, the agents the next shots show) and to free the variants not taken.

## User decisions (2026-10-16)

- **Native audio mixer: yes.** The preload agent found the audible underruns come from isolate-group stalls (shared-heap GC, CPU), not loading: the render isolate runs only ~23 ms ahead. The mixer and DSPs move to a native thread, matching our Dart mixer's output. Built on `fix-mixer` (Rust, [[status-native-mixer]]).
- **Flutter engine patch (perf E): yes, after the round-2 queue.** Spec and plan: `docs/superpowers/specs/2026-10-16-perf-e-engine-design.md`, `docs/superpowers/plans/2026-10-16-perf-e-engine.md`. Needs ≥ 25 GB free, the Xcode Metal Toolchain, depot_tools and a 2–3 h build (best overnight).
- **UI scenes load at startup (2026-10-16):** every UI scene host of the slice loads and warms up before play, under the loading screen (Ep101: 72 hosts, 2.0–2.6 s), instead of the first time the game opens it mid-play. `--ui-preload=off` turns it off. See [[status-perf]] "Scene loads off the frame".
- **Disk:** `tools/toolchain/clean-work.sh` (dry run by default, `--yes` deletes) clears agent mirrors, worktrees and (with `--slices`) test slices in `data/work`, keeping the protected dirs and anything marked `.in-use` or used by a running process. The safety check blocks agent `rm -rf`, so the user runs it.

## User decisions (2026-10-17)

- **Voice lines trimmed by their contribution curve** (25 `[pickup]` lines in Ep101, e.g. Petra's "Sorry, Je—"; the exe trims them too, footage-confirmed): stay faithful for now.
- **The six blockless crafting lines** in `env_wildernessMine_cs_tunnelPassage_34` (silent in the exe as traced): stay silent for now.
- **Engine patch (perf E):** go, fully, overnight (Metal Toolchain install, depot_tools, gclient sync, the build) — the user's permission.
- **Branches:** `sp4` fast-forwarded into `main`; the agent's `fix-port` branch deleted from origin.
- **Next content:** S1 Episode 2 (Ep102), not Season 2 (the user's correction).

## User decisions (2026-10-17, afternoon)

- **The patched engine becomes the default** for play.sh (arm64, fast); universal apps only through `apps/mcsm_player/tool/universal_app.sh` when sharing; `.env` can turn it off.
- **Built engines are published as GitHub release assets** on the private repo (`$MCSM_ENGINE_REPO`), with a fetch script so other machines download instead of building.

## User decision (2026-10-18): Render Quality as a setting

Follow-up (2026-10-18, after the trace showed S1 has no menu entry): the setting stays in our F1 debug panel for now — "we will be overriding menu system drastically when s2 lands to combine everything under one s2-like style, but thats for future". The full low-quality frame (level 1: no HDR/deferred passes, separate shadow pass, 512² maps, its own shaders, FXAA) is not ported for now. Overnight order: Ep102 headless sweep, then SMAA (the shipped PC default at top quality), then slice Ep103.

Depth of field has two exe paths (top Render Quality; lower: half blur step, smaller far blur — `MCSM_DOF_QUALITY=1`). The top one matches the real game at the PC's top quality; the YouTube footage matches the lower one. The user chose "a setting, like the original's Render Quality option": the game's own options menu sets it, it persists with the game's preferences, and the renderer applies every switch the exe ties to it (traced); default top.

Done on `fix-renderquality` ([[status-render-quality]]): traced and oracle-checked. S1's own menus have **no** Render Quality control (only prefs.prop; S2 added one), so the setting is the F1 panel's control (saved with the prefs) and `--render-quality`; the level comes from S1's Project.lua as in the exe. The look applies the DOF switches; with the exe's level-1 target sizes the DOF blur is nearly the same at both levels, so the footage's weaker blur is not Render Quality. Level 1 changes much more in the exe (no G-buffer, shadows as their own pass, 512² maps, own shaders, FXAA instead of SMAA) — not ported. Decisions for the user: a menu entry (S2-style) or not; port level 1 or not; SMAA (the PC default at top quality).

## Waiting on the user

- **The live slice swap:** the reslice with the logic-item fix (41b80c6, dump 58: Jesse can't walk in the temple hub) is in `data/work/slice-ui/slices/ep101`; moving it into `converted/s1/slices/ep101` is blocked for agents (shared data), so the user does it.
- **To check in play:** jagged edges (no MSAA, as S1); whether the dragon costume stays on Reuben in `cs_dragonCostume_12` (19040ca's traced detach rule).
- **The user's save store `data/saves/default`** got `_saveslot1_checkpoint10` (and store.json) at 08:56 on 10-15 from an agent's real-time run without `--saves=off`. Run snapshots are under `data/saves/snapshots/`; ask before restoring.

Related: [[status-episode]], [[status-perf]], [[status-debug-tools]], [[feedback-agent-workflow]].
