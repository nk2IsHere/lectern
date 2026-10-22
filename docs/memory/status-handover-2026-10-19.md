---
name: status-handover-2026-10-19
description: Coordinator handover 2026-10-19 — what landed, the three agents stopped by the spend limit (sweep102, smaa, bow) with their branches, saved patches, VMs and next steps, the coordinator tools, user decisions, the queue
type: project
---

The coordinating session ran out of its org spend limit on 2026-10-19. Its three background agents stopped mid-task and **will not be restarted**. Their full requests (verbatim), findings, where each stopped and how to carry on are in docs/superpowers/plans/2026-10-19-handover-agents.md. **Update (2026-10-19 evening):** a new coordinator session took the three tasks back up with fresh agents of the same names, each continuing on its own worktree, mirror, branch and VM (sweep102 → VM 3, smaa → VM 2, bow → VM 1). Disk was at 77 GB free then, and the brief was updated to match (base sp4, stop under 10 GB). Their code is on the branches `wip/sweep102`, `wip/smaa`, `wip/bow` (main repo and origin; uncommitted work committed as a final WIP commit); their scratch files are in `data/work/coordinator/agents/<name>/`.

## Landed on sp4 = main (2026-10-18/19)

FMOD leftovers (chorus, property 9 start offsets, scatterer pitch AHDSR, snapshot instruments; f7d7ecf), the Axel-branch Nether re-check (all matched the exe, docs only), Render Quality (F1 dropdown, `--render-quality=`, S1's Project.lua sets the level, menu settings now persisted; 5812630), the per-scene reverb (the bottom scene's reverb interface, all episodes) and the chore-apply sort (c8a6a21), the save freeze fix (SaveGameToBundle indexed: 1.4 s → ~10–40 ms) and the F1 god mode switch (b7da2bf), gpu_bench analyzer errors and a flaky stream test (df2f0e2), the oracle VM per agent (da3e0e5, d9c2601).

Judged faithful by the exe (not changed): the double runJesseRun QTE prompt (Dialog_TransitionToTime race, same four ChorePlays in the exe), the middle minecart (obj_mineCart2 measured every frame), the Ep102 far tunnel / fog / portal on the Axel branch, the ghast-reveal DOF.

## The three tasks (taken back up 2026-10-19 evening)

Each has a worktree `data/work/src-<name>` (branch `fix-<name>` in the scratch clone `data/work/c2-src`, based on sp4) and a build mirror `data/work/mcsm-<name>`, both marked `.in-use` so `tools/toolchain/clean-work.sh` keeps them. Uncommitted work was also saved to `data/work/coordinator/patches/<name>.patch` plus `<name>.untracked.tar` (untracked files).

1. **sweep102** (overnight order item 1: Ep102 headless sweep; oracle VM 3). Committed: 070cbd4 footsteps — Footsteps2 as the exe runs it (traced 0x804b10/0x804940/0x8046a0; no footsteps played anywhere before; checked on VM 3), 3d06f51 music fade-out with the track's Fade Time (FadeOut 0x5fd110). Uncommitted: slicer changes (`slice_walk.dart`, `slice_job.dart`) and `episode_probe.dart` — unknown state, read the patch. It was adding a fade-out variant test when it stopped. Still to do: the rest of the sweep (every Ep102 scene to the end, choice sets A and B, warnings/unbound names/missing clips/stuck states), the Ep101 sweep for the same causes, a report table; say whether the live ep102 slice needs a reslice.
2. **smaa** (item 2: SMAA as the shipped PC game; oracle VM 2). Nothing committed yet. Uncommitted: SMAA passes in mcsm_look_scene (`smaa.dart`, `tt_smaa_edges/weights/blend.frag`, `tt_smaa.shaderbundle.json`), `mcsm_look/lib/src/anti_aliasing.dart`, a `look_smaa_test.dart`, and plumbing in the player/game (args, session, frame, game_view, extractor). It stopped while opening the exe's debug menu for Town Fair reference frames. Facts so far: docs/formats/visual.md "Render Quality" and its AA correction (SMAA by default at level 0 via the `FX anti-aliasing` pref, 0x66c8f0).
3. **bow** (Ep102 dump 10 draw, dump 4 aim at the ghast; oracle VM 1). Committed: 7761246 oracle tools (`dt.sh` fixed-dt slow motion via the float at 0xdd3d00, `peek.sh`, `findagent.sh`, `chain.sh`, Agent/Node layout in engine-api.md, the bow-phase route). Untracked: `packages/mcsm_game/tool/bow_probe.dart` (ours: contributions, joints, overrides). Finding: the "Ghast Fight w/Axel" debug start gives Jesse no arrows, so WeaponRanged.lua makes the bow melee and the exe comparison so far is invalid. Next: give the exe arrows (set Ep101 "Crafted Bow"/"Crafted Arrows" or `Inventory - Arrow` via Lua or memory, or use a save that crafted the bow), then chain.sh the bow and arm/spine bones in the ranged idle and a held draw, compare with bow_probe, fix what differs (ours: the bow idle already holds the bow at the face, the draw barely moves it, so no visible aim). VM 1's game is running with dialog jumps patched: boot.sh first.

## Coordinator tools (persisted from the session scratchpad)

`data/work/coordinator/`: `AGENT_BRIEF.md` (the shared agent brief: worktrees, mirrors, heavy steps, verification rules, fix proactively, same-branch footage, disk), `heavy.sh` (2 machine-wide slots, nice 15 unless `HEAVY_FG=1`), `vmlock.sh` (only needed if two agents share a VM), `land-gate.sh <mirror>` (landing checks for `data/work/land`: `GATE_DART="packages/… …"` package tests run from each package's folder, cargo test (debug), audio_out flutter tests, `flutter analyze --no-fatal-infos`, player tests, release build with the local engine, the realtime isolate integration test), `QUEUE.md`. Landing: worktree `data/work/land` from sp4, cherry-pick the branch (`--empty=drop`; skip a cherry-picked sp4 commit), strip any Claude trailer, run the gate, `git merge --ff-only land`, push sp4, `git fetch . sp4:main`, push main, refresh c2-src's sp4.

Oracle VMs: one per agent — [[reference-exe-oracle]] (VM 1 mcsm-win 2222, VM 2 mcsm-win2 2223, VM 3 mcsm-win3 2224; `MCSM_VM=n`).

## User decisions (2026-10-18)

Up to 3 agents at a time (2 from 2026-10-20, after ep103). Render Quality stays in the F1 panel ([[goal-s2-menus]]); the full low-quality frame isn't ported. Overnight order: Ep102 headless sweep, SMAA, slice Ep103. The double QTE prompt stays as the exe has it (not asked to remove).

## Queue after the three above

Slice Ep103 to Ep102's level (needs disk: ~39 GB free on 2026-10-19 after Arq released its snapshot; Arq snapshots can hold deleted files, so frees may not show at once). Then: why the YouTube footage blurs less than ours (not Render Quality; maybe resolution), the Location Info scan cost in the player (status-perf), the UI isolate's ~21 ms frame (the look's CPU side).

## 2026-10-20 (new coordinator)

Landed: smaa (1eb875d, standard SMAA), bow (b7d4efa, faithful: no code change), ep103 (875c6ff, slice live), sweep102 (0371bdf: footsteps, music fade, inline-image glyphs, scene-switch sound timing, UI clips, walk-box names), perf batch 1 (8e0539d: ~3× faster on the user's Ep102 route, peak memory 8.9 → 5.9 GB). ep101/ep102/ep103 resliced live at 0371bdf (old kept as `.prev`). `perf` is paused (user moving): resume it on the chore engine first. Its WIP commit 3169e0e is not landed. Open user decision: 3D render resolution. Coordinator notes: data/work/coordinator/QUEUE.md.

**Branches (2026-10-20):** only `main` now ([[decision-main-only]]). The landing steps above that say sp4 / `git fetch . sp4:main` are replaced by that note's landing line.

## 2026-10-21 (late, before the session limit)

- **On main (0ebadf52):** perf batches 1–11, perfsim's batches (chore SoA, scene setup preloaded, lookups, mixer atomics on separate cache lines, jobs at utility QoS, thread-ownership note), the frame history + F7 review (dc73a48d), the audio declick (d039e7f), the Linux runner's separate UI thread.
- **Agents:** perf (UI/GPU/memory; worktree data/work/src-perf, branch fix-perf, notes in data/work/coordinator/agents/perf/NOTES.md) and perfsim (sim; data/work/src-perfsim, fix-perfsim, status-perf-thread-ownership.md) were asked to wrap up: proper commits ready to land, unfinished work in one labelled WIP commit (not to be landed). Land with `data/work/coordinator/land-gate.sh`: merge only on GATE OK, commit lists as zsh arrays.
- **In flight:** perfsim's zero-copy pose handover (user said "we can try"; spec docs/superpowers/specs/2026-10-21-zero-copy-poses-design.md); the container-mutation replica fix.
- **Waiting for both agents to finish:** the engine patch + `mcsm6` release (user approved). The list with evidence is in perf's NOTES.md "engine patch (mcsm6)": per-attachment formats, the new-gen size flag in release, glow mask in the scene pass, retained/indirect encoding for static items, profile-build tooling flags.
- **Rejected by the user:** separate heaps or engines for the sim, any IPC-style boundary. Rules: at most 2 agents, main only, CI paused (Actions minutes used up), Windows VMs paused on the workstation (`docker unpause` when needed).
- **Wrap-up landed (2026-10-21):**
  - perf's final commits: particle/world-text files parsed once per process off the UI isolate, preloaded hosts re-reading looks once per pass, two more mcsm6 items (e9f2a62d). perf has nothing left unlanded.
  - perfsim's: the container-mutation replica fix, the zero-copy pose handover, the ownership note (31cbd1f4). The coordinator checked treehouse D1 captures (10.53/40 s, frames, audio and events, inline and isolate) byte-identical to main before merging.
  - Not landed: perfsim's WIP f58e5008 on fix-perfsim (Linux sim placement: written, not measured).
  - Next steps are in perf's NOTES.md and status-perf-thread-ownership.md. Reconcile the remaining work with the user after the session limit resets.

## 2026-10-21 (night): run 20261021-173527's issues

- **Landed:** looks (a3d80a15: runtime lights so hint dots are lit, macOS NSCursor hidden over the game area, per-agent alpha-sort depth, Ep102 colour checks in visual.md) and cuts (28db3723: Movers at the exe's frame step + lazy poses, so lights and look-ats turn in the cut frame; no shadow-caster cap, atlas up to 8×8; cut_probe/chore_voices tools). Old route recordings drift in interactive stretches since cuts (frame order changed).
- **Open from that run:** dump 12 glasses (user: red and blue lenses, Xbox footage at data/reference/oracle/ep102-axel/footage_xbox_announcer_glasses.png; ours and the WARP exe draw near grey; suspect vertex colours), dump 22 Magnus self-shadow flicker (exe close-up), dump 4 (arm/box, orange line), the bigger shadow atlas's GPU cost and memory in crowds, user to check macOS shake-to-locate. Floating fire (5) and flying lever (24) are shipped chore data, unconfirmed on the exe (the Magnus Courtyard debug start stalls in the VM).
- **Running:** `engine` agent (mcsm6: per-attachment formats, release new-gen flag, profile flags, MRT glow, retained encoding; worktree data/work/src-engine, branch fix-engine, VM 2 for Windows builds). The coordinator publishes the GitHub release after landing. Coordinator notes: data/work/coordinator/QUEUE.md.
- **User, 2026-10-21 night:** one-agent mode until the user says otherwise. The four open items (dump 12 glasses, dump 22, dump 4, shadow atlas cost) go to an agent only after mcsm6 is built and released.
- **Paused by the user (2026-10-21 night)** — resume only when the user says to continue. To resume: read data/work/coordinator/agents/engine/NOTES.md (where the `engine` agent stopped; worktree data/work/src-engine, branch fix-engine, mirror data/work/mcsm-engine, sources under $MCSM_DATA/engine), start one agent (`engine`) to continue from it, then the four open items above after mcsm6 is released. The user will allow 2 agents again later. Land with `land-gate.sh <mirror name>` (a name, not a path), merge only on GATE OK.
- **2026-10-22:** resumed (one agent). mcsm6 landed (94075745) and released (engine-deb287481e3c-mcsm6): per-attachment formats (occlusion RGBA8 + R32F, −364 MB in WildernessTile), release new-gen 64 MB (scavenge pauses ~41 → ~19 ms/s), retained occlusion draws (−0.2..−0.3 ms), glow mask over the prepass behind `--glow-mask=prepass` (off; user to judge, refs data/reference/oracle/mcsm6-glow). Next agent `issues` on the four open items.
