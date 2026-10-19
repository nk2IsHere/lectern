# Handover, 2026-10-19: the three agents stopped by the spend limit

The coordinating session hit the org's spend limit; its three background agents stopped mid-task and will not be restarted as they were. This file keeps everything needed to carry each task on: the request each agent got (verbatim, with follow-up messages), where it stopped, its findings, its code and where that code is now.

**Where the code is.** Each agent's branch, with its uncommitted work committed as a final "WIP" commit, is kept in the main repo as `wip/<name>` and pushed to origin (`wip/sweep102`, `wip/smaa`, `wip/bow`). The branches are based on sp4 of 2026-10-18/19. Their worktrees `data/work/src-<name>` and build mirrors `data/work/mcsm-<name>` are kept (marked `.in-use`). Scratch files the agents wrote (probe outputs, oracle scripts, comparison scripts) are copied to `data/work/coordinator/agents/<name>/` (PNG frames left out). The uncommitted diffs were also saved as `data/work/coordinator/patches/<name>.patch` before the WIP commits.

**Shared rules for every agent** are in `data/work/coordinator/AGENT_BRIEF.md` (worktrees in the scratch clone `data/work/c2-src`, build mirrors, `heavy.sh` at nice 15, verification at the user's moment with recorded frames, fix proactively and sweep, same-branch footage, the exe oracle, disk limits). Each request below began with "read the shared brief fully and follow it".

---

## 1. `sweep102`: the Ep102 headless sweep (user's overnight order, item 1)

**Request (verbatim):**

> Name: `sweep102`. Base: `sp4` in the scratch clone. Build mirror `data/work/mcsm-sweep102`. **Your oracle VM is VM 3** (`MCSM_VM=3` with tools/oracle; mcsm-win3, SSH 2224; yours alone, no lock; boot.sh first). Other agents: `ghastqte` (Ep102 NetherTransition) and `bow` (combat bow) — leave their areas to them, but list anything you find there in your report.
>
> The task (user's overnight order, item 1): Ep102 headless sweep. The user plays Ep102 (Axel branch, choice set A; data/converted/s1/slices/ep102) and reports bugs scene by scene. Get ahead of them: play Ep102 headless from start to its end (every scene: PreviouslyOn recap, NetherTransition, the Magnus courtyard/Boom Town scenes, and on to the episode end), on both choice sets (A and B) where the branches differ, with the QTE/struggle autopilot and routes that steer free walks/combat (route_bench.dart, route_check.dart, the routes in apps/mcsm_player/tool/routes; status-ep102.md, status-episode.md). Collect everything the game logs as wrong: unbound engine names, Lua errors, missing clips/voices/lipsync, unresolved resources (audit.json/unresolved lists), warnings, a stuck state (dialog never advances, a free walk that can't be finished), scene transitions that fail. Then fix the general causes (converter/slicer gaps → reslice into your own dir to prove; runtime/bindings → code), sweeping Ep101 too for the same causes. Where a question is "what does the exe do", use VM 3. For anything visual you can't check headless, take real-time recorded frames at the spot and look at them.
>
> Known items not to redo: the reverb per bottom scene (fix-magnus), the Location Info scan cost (status-perf). Recent user reports for Ep102: runs 20261017-144809, 20261018-153222, 20261018-205331 — skim them for patterns.
>
> Report: a table of what the sweep found (scene, symptom, cause, fixed by commit / not fixed + why), commits, whether the live ep102 slice needs a reslice, tests run.

**Follow-up (verbatim):** "One lead to include: the magnus agent saw the exe play `FS_Stone_Walk_multi_03` footsteps every 0.33 s in the Magnus courtyard opening (entered from the debug menu, female Jesse) while our opening plays none. It may come from the debug entry, or be a real gap (walk animator footstep events / sound props on the walk clips). Check it on VM 3 entering the way a real playthrough does if you can, and in our event log." Later: disk was nearly full; slice only what proves a fix.

**Where it stopped:** adding a fade-out variant test; it had just added a footsteps bridge test.

**Done (committed, on `wip/sweep102`, not landed):**
- 070cbd4 **footsteps**: Footsteps2 as the exe runs it (traced 0x804b10 / 0x804940 / 0x8046a0): each character's heels step below Min Height after rising over Max Height, and the sound system plays the selected or default bank's event at the foot with the module volume. Checked against the exe on VM 3 (Magnus courtyard griefers; treehouse Jesse/Olivia/Reuben). **No footsteps played anywhere before** — this affects every scene of both episodes.
- 3d06f51 **music fade-out**: a track let go with a Fade Time fades its controller's contribution linearly to 0 (FadeOut 0x5fd110, step 0x5fd520), then stops, instead of stopping at once; orphans and adopted tracks fade with their own Fade Time. docs/formats/audio.md updated.
- 80fce96 (WIP): `packages/mcsm_game/tool/episode_probe.dart` gains `--route`, `--god`, `--combat` and `--freewalk` (a selectable-use free-walk driver), the footsteps bridge test, an unfinished fade-out variant test, and uncommitted slicer edits in `packages/mcsm_convert/lib/src/slice/slice_walk.dart` and `tools/mcsm/lib/src/slice_job.dart` whose purpose is unknown (read the diff before keeping them).

**Sweep results so far** (`data/work/coordinator/agents/sweep102/`; `batch.sh` runs episode_probe per line `name|args`, outputs per run dir: `problems.txt`, `unbound.txt`, `events.txt`, `log.txt`):
- Unbound engine names: 0 in every run.
- `newA` (new game, choice set A, god mode + combat + free walk drivers): **stalls at 219.5 s in NetherTransition** (playmode/dialog nil, "STALL since 219.5"). Not yet known whether it's the probe's combat/free-walk driver or the game.
- Missing data: `no lipsync` for Reuben lines 367148743, 367148948 (the archive has no voice for 367148948 either), 367159551; `no clip skM1_minecraftGM_handPointRight.anm for skM1_jesse` (mc2); `no clip ui_action_arrowMoveForward.anm for ui_action_arrowCurved`.
- Runs planned in `b4.txt` (choice set B; EllieCourtyard/EllieInterior with "2 - Went To Ellie With Olivia"; SorenCourtyard/SorenInterior) — not run.
- `sweep101.txt` / `sweep102.txt` / `sweep_keys.txt` / `sweep_raw.txt` are earlier sweeps' key lists (from 10-17), kept for reference.

**To carry on:** land the two commits (gate: mcsm_audio, mcsm_game tests; the D1 capture changes by the footsteps — check it's intended), find the 219.5 s stall, run the B/Ellie/Soren lines, chase the missing clips (slicer or real gaps), finish the report table, sweep Ep101.

---

## 2. `smaa`: SMAA as the shipped PC game (user's overnight order, item 2)

**Request (verbatim):**

> Name: `smaa`. Base: `sp4`. Build mirror `data/work/mcsm-smaa` (disk tight: APFS clone of a mirror). **Your oracle VM is VM 2** (`MCSM_VM=2`; mcsm-win2, SSH 2223; reboot the game with boot.sh). Other agents: `bow` (VM 1) and `sweep102` (VM 3).
>
> The Render Quality trace (docs/formats/visual.md "Render Quality" and its Anti-aliasing correction; status-render-quality.md) found that the shipped PC game draws **SMAA** by default at top quality: the prefs key `FX anti-aliasing` is true by default, type 0, the final AA step picks SMAA vs FXAA at 0x66c8f0; the oracle VM confirmed this at level 0. We have no SMAA. This is likely the jagged edges the user sees.
>
> Do: trace the exe's SMAA exactly — which preset/variant (1x, T2x, S2x?), its passes (edge detection: luma/color/depth, the threshold; blending weights with its area/search textures — where the exe gets them: shader pack or embedded; neighborhood blending), the render targets and formats, where it sits in the post chain (after tone mapping/glow/gobo? before UI?), and its shader programs in the shader pack. Confirm in the real game with VM 2 (cdb: the post chain, the targets; screenshots of edges vs ours). Then implement it in our look (mcsm_look / mcsm_look_scene, Metal and GLES from one source), driven by the game's `FX anti-aliasing` pref and the Render Quality level as the exe chooses (level 0: SMAA when the pref is on; level 1: FXAA — keep level 1's choice documented), with a `--aa=` override for tests. Verify against the exe's frames at the same shots (treehouse D1, a Nether/TownFair shot): edges should match closely. Keep captures deterministic; D1 captures will change (say how much and where). Measure the pass's cost (HEAVY_FG=1).
>
> Report: what the trace found, commits, before/after frames, cost, whether captures changed.

**Follow-up:** disk nearly full; make the mirror an APFS clone of `mcsm-ghastqte`.

**Where it stopped:** about to open the exe's F1 debug menu on VM 2 and go to Town Fair for reference frames. Nothing was built or verified.

**Code (all in 37db56f, WIP, on `wip/smaa`):** shaders `packages/mcsm_look_scene/shaders/tt_smaa_edges.frag`, `tt_smaa_weights.frag`, `tt_smaa_blend.frag` and `tt_smaa.shaderbundle.json`; the pass `packages/mcsm_look_scene/lib/src/smaa.dart`; `packages/mcsm_look/lib/src/anti_aliasing.dart` (the pref + Render Quality → SMAA/FXAA/none); `--aa` plumbing through `apps/mcsm_player/lib/src/app/args.dart`, `scene_host.dart`, `session.dart` and `packages/mcsm_game/lib/src/{session,sim/extractor,sim/frame,sim/game_view}.dart`; a scene key in SceneLook; `apps/mcsm_player/integration_test/look_smaa_test.dart`. Whether the shaders follow the exe's SMAA exactly (preset, thresholds, area/search textures) is not recorded — **the exe trace was not written down anywhere**; treat the shaders as a draft until it's done.

**Scratch** (`data/work/coordinator/agents/smaa/`): `oracle/aa.sh` and `aaon/aaoff/aaread/aarun/aafree/aafreeze.cdb` (cdb scripts to switch and read the exe's AA state and freeze a frame), `aa_probe.dart` (headless prefs check), `py/cmp_aa.py` + `pngio.py` (edge comparison), `itest.log`.

**To carry on:** do the exe trace (preset, passes, textures, place in the chain) and write it into visual.md, check the draft against it, build, take exe vs ours edge frames (D1, Town Fair, Nether), measure the cost, land.

---

## 3. `bow`: the bow draw and aim (Ep102 dumps 10 and 4)

**Request (verbatim):**

> Name: `bow`. Base: `sp4`. Build mirror `data/work/mcsm-bow`. Another agent (`renderquality`) works on depth of field and the options menu: stay out of those.
>
> The task: the bow-draw pose (Ep102 dump 10). Read docs/superpowers/plans/2026-10-18-open-items.md Task A, row "The bow-draw animation": e267e9d fixed the sound (sfx_Bow_Draw restarting on every reversed frame). Still open: the pose. A short click plays `combatDrawBow` (nested FireDrawBow from 0.618 × 1.1 s) and AttackRelease plays it backwards to 0; ours snaps up to the drawn pose and back to the 50/50 HoldBow/AimsBowAndArrow idle, which follows the data — but the user reported it as wrong, and the user's evidence beats "it follows the data" unless proven. The dump: Ep102 run 20261017-144809, dumps/10.
>
> The way to settle it is the exe oracle (the "Nether Transition w/Axel"/"Ghast Fight w/Axel" debug buttons reach Ep102 combat). The previous blocker was that the joint memory layout wasn't mapped. Options, cheapest first: (a) screenshot runs of a short click and a long hold in the real game vs our recorded frames of the same input; (b) log the chore/animation calls (contribution, time, clips, blend weights) at the bow click with cdb; (c) map the joint layout only if needed.
>
> Find what the exe does differently (blend weights, the reversed playback, a fade-out of the draw, the idle's mix, the AttackRelease timing) and fix the general cause in our chore/animation code; sweep Ep101/102 for other chores played backwards or with the same pattern. Verify at the user's moment against the oracle's frames. Document facts in docs/formats/ ([ORACLE]).

**Follow-ups (verbatim, in order):**
- (pause, then cancelled) "Change of plan: a slot freed, so don't pause — carry on. New report from the user for you, same area: run data/runs/20261018-205331 dumps/4 (F12 at 186.635 s, the "Skewered! Ha!" shot, Ep102 Axel branch, user's build = sp4 HEAD without your branch): "bow draw now actually properly draws, but jesse doesnt point with the bow to the ghast". So on sp4 the draw looks right to the user; what's missing is the aim toward the target (Combat.lua's aim/look-at/aim blend toward the ghast, or an aim pose/IK the exe applies). Make it part of your task, verified at that moment against the real game (Axel branch). Don't change the draw itself unless the oracle shows ours differs."
- VM 1 is yours alone; keep VM sessions short.
- (last) "Keep going — take the cheap route: get arrows into the exe's debug start. Options, cheapest first: (a) set the Ep101 logic key ("Crafted Bow"/"Crafted Arrows", or `Inventory - Arrow` directly) by running a Lua line in the game — call the exe's own Lua dostring/ExecuteScript with a string written into memory, or break in a Lua call path and patch its argument — then press "Ghast Fight w/Axel"; (b) write the logic prop's value in memory with cdb; (c) a save that crafted the bow. Then measure the ranged idle and a held draw (chain.sh on the bow and the arm/spine bones) at the ghast, compare with ours (bow_probe), and fix what differs — including the aim at the ghast (dump 4). Commit bow_probe.dart too."

**Where it stopped:** right after that last message; it had written `ora_arrow.sh` (in `data/work/coordinator/agents/bow/`) for the arrows step.

**Findings (its report before the last message):**
- On sp4 the user says the draw looks right now (dump 10). Ours: `combatDrawBow` snaps straight to the drawn pose, AttackRelease plays it back to 0, Jesse snaps back to the idle mix (`combatIdleBow` at −1000 plus the dialog's style idles at −600: `skM1_idle_jesseConfusedA`, `jesseStandAction`, the sword idle `jesseHoldSwordClose`, all still playing while Jesse holds the bow). Headless traces match the chore data.
- Dump 4 (179–182.7 s): Jesse's root faces the ghast in ours with the same yaw as the exe (measured live); the ghast is ~32° above him. Our bow idle (AimsBowAndArrow on the upper body) already holds the bow at the face (bow node y 1.41); the held draw (shootArrow at 1.1 s) puts it at y 1.408 — so the draw shows almost no aiming motion. Best explanation of what the user sees; **not proven against the exe**.
- **The exe comparison so far is invalid**: "Ghast Fight w/Axel" gives Jesse no arrows; WeaponRanged.lua makes the bow a melee weapon when `Inventory - Arrow` is 0 (Episode.lua gives 3 arrows with Ep101 "Crafted Bow", 4 with "Crafted Arrows"). The exe's bow idled low at the hip (node y 0.88) and a held click never drew.
- Exe facts established: how to reach the bow phase (patch the dialog's 4 `timer_catchGhast` jumps to `cs_startCombat` with a non-invasive cdb, let Jesse die, "continue", A for the QTE; agents are re-created on each continue); where the exe keeps an agent's name and node and a node's local/global/parent transforms (skeleton bones are nodes up to Jesse's root — the "joint layout" blocker is solved; documented in engine-api.md); the float at 0xdd3d00 as a fixed frame dt (`dt.sh`, deterministic slow motion; `dt.sh 0` restores).

**Code:** 7761246 oracle tools (`tools/oracle/dt.sh`, `peek.sh`, `findagent.sh`, `chain.sh`, `vm/cdbpv.ps1`, `vm/ctl_chain.cdb`; docs in engine-api.md, reference-exe-oracle.md, the open-items bow row); 0d03627 (WIP) `packages/mcsm_game/tool/bow_probe.dart` (ours: contributions, joints, overrides). 5b7ff98's frame-by-frame shot scripts were removed by 7761246 (superseded by fixed-dt slow motion). Not landed.

**State:** VM 1's game runs Ep102 with the dialog jumps patched (boot.sh clears it); no cdb attached; fixed dt 0; a harmless `oracle-fshot` scheduled task is registered.

**To carry on:** give the exe arrows, measure the ranged idle and a held draw at the ghast (bow + arm/spine bones with chain.sh vs bow_probe), then: if the exe's ranged idle sits low too, the cause is the idle mix (`combatIdleBow` at −1000 under the style idles; the mixer's group weights below full weight are an open oracle question); if the exe's drawn pose aims up at the ghast, find what tilts it (the data has no procedural aim for this weapon).
