---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-04)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- S1 is done: all eight episodes play from a new game to the main menu, and every reported bug is fixed or proven faithful.
- The restructure ([design](../superpowers/specs/2026-11-02-restructure-design.md)) is done: docs, lint, every package group split and commented; the size and comment checks are strict everywhere, and the oracle harness reads its addresses from per-exe data files.
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten is complete short of shading (materials, probes, the shadowed-light pass, all 30 scenes within tolerance of the exe; the renderer contract in docs/formats/s2/enlighten.md; probe-heavy scenes over the 4 ms budget, left for the perf runs); S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c is done: the treasure room plays headless on S2's Lua from its debug start to the scene's end on all four branches, with every chore, line, voice, sound and the save's event log on the exe's frame, except footsteps, which wait for the renderer's visibility-driven pose updates; S2d (the look): the treasure room draws in the realtime player with S2's own renderer on the exe's translated shaders (87 of 90 acceptance frames at s = 1.000 ± 0.005), in real time at about 63 fps at p50 on the reference Mac with the fast shader form (p95 over budget from UI-thread work); every one of S2's 68,865 shaders compiles; the engine phase shipped as mcsm9; S2e (audio) is done (FMOD 1.09 in both mixers); see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is at the latest restructure landing; it is pushed to origin after every gate.
- S2's live slice: `$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201` at 82dc57be, with the UI and logic scenes S2's Lua adds and its shaders (3,465 programs in the fast form).
- S2c reference for "unchanged" checks: `$MCSM_DATA/reference/s2c/current` → s2c4 (the treasure room's four branches to the scene's end against the S2 oracle).
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs, with snapshots every 15,000 frames so checks run in chunks of at most about ten minutes; it holds through the whole restructure.
- Engine release: `engine-deb287481e3c-mcsm9` (`third_party/flutter_engine/RELEASE`): S2's engine features on Metal and Vulkan, impellerc for S2's shaders, Impeller's text-shadow cache keyed by content.
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- Nothing: the project is paused from 2026-11-04 for about a week (usage limits). No agents run.

## Next (after the pause, in order)

- S2 native graphics ([spec](../superpowers/specs/2026-11-07-s2-native-graphics-design.md)), the owner's first priority, until all shaders and graphics are native: every shader the treasure room uses is native, compute included, and all 303 materials generate. Next: glTF materials and our own buffer layouts, and effects later episodes reach. After shaders, Enlighten's `.bin` data into readable formats.
- The S2 renderer's open items (the S2d spec's "L2–L6" next steps): A1 and the first-choice frame recaptured with main's harness, the face program the slice lacks, the UI thread's p95, motion blur and Bokeh, Enlighten's shading in Rival Town, the tablet preset; then one engine release for the gaps it lists.
- Ep201 playback on from the caves (the S2g spec's "Where it stands" / "Next"): the exe's drive after a swap, the caves' reference, the NavCam follow gap.
- Re-prune the docs after S2.

## Open for the owner

- Push main once GitHub is back (it is ahead of origin; GitHub was down on 2026-11-04).
- S1's additive animation weights: S2 found the exe blends them with the slerp formula; switching S1 would move its corpus and D1 at float level.
- Old agent scratch in data/work/coordinator/agents (about 14 GB: perf2, engine7, perf4, perf3).
- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
