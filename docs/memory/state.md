---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-03)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- S1 is done: all eight episodes play from a new game to the main menu, and every reported bug is fixed or proven faithful.
- The restructure ([design](../superpowers/specs/2026-11-02-restructure-design.md)) is done: docs, lint, every package group split and commented; the size and comment checks are strict everywhere, and the oracle harness reads its addresses from per-exe data files.
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten is complete short of shading (materials, probes, the shadowed-light pass, all 30 scenes within tolerance of the exe; the renderer contract in docs/formats/s2/enlighten.md; probe-heavy scenes over the 4 ms budget, left for the perf runs); S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c is done: the treasure room plays headless on S2's Lua from its debug start to the scene's end on all four branches, with every chore, line, voice, sound and the save's event log on the exe's frame, except footsteps, which wait for the renderer's visibility-driven pose updates; S2d (the look): the treasure room draws in the realtime player with S2's own renderer on the exe's translated shaders (87 of 90 acceptance frames at s = 1.000 ± 0.005), still CPU-bound at about 25 fps; every one of S2's 68,865 shaders compiles; the engine phase shipped as mcsm9; S2e (audio) is done (FMOD 1.09 in both mixers); see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is at the latest restructure landing; it is pushed to origin after every gate.
- S2's live slice: `$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201` at d8fab4ae, with the UI and logic scenes S2's Lua adds.
- S2c reference for "unchanged" checks: `$MCSM_DATA/reference/s2c/current` → s2c4 (the treasure room's four branches to the scene's end against the S2 oracle).
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs, with snapshots every 15,000 frames so checks run in chunks of at most about ten minutes; it holds through the whole restructure.
- Engine release: `engine-deb287481e3c-mcsm9` (`third_party/flutter_engine/RELEASE`): S2's engine features on Metal and Vulkan, impellerc for S2's shaders, Impeller's text-shadow cache keyed by content.
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- s2r: the S2 renderer's second round: 60 fps, the UI pages and dialog layout, per-draw program selection, Enlighten's shading, the remaining passes.
- s2g1: all of Episode 201 headless against the oracle (new game, recap and treasure room done; Beacon Town next).
- Agents run up to three at a time.

## Next

- Re-prune the docs after S2.

## Open for the owner

- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
