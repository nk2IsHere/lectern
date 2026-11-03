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
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten's solver (`mcsm_enlighten`: loader, input lighting, solve, bounce, probes, within tolerance of the exe and under its 4 ms budget with two or more workers) is on main; S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c plays the treasure room headless on S2's Lua through the first choice, with chores, lines and voices on the exe's frames; S2d (the look) is designed, its shader translator is on main (every one of S2's 68,865 shaders translates; the captured passes match the exe), and its engine phase is in progress; S2e (audio) has started; see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is at the latest restructure landing; it is pushed to origin after every gate.
- S2's live slice: `$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201` at d8fab4ae, with the UI and logic scenes S2's Lua adds.
- S2c reference for "unchanged" checks: `$MCSM_DATA/reference/s2c/current` (the treasure room to its first choice against the S2 oracle).
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs, with snapshots every 15,000 frames so checks run in chunks of at most about ten minutes; it holds through the whole restructure.
- Engine release: `engine-deb287481e3c-mcsm8` (`third_party/flutter_engine/RELEASE`).
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- eng9: release mcsm9, the one engine rebuild for S2 (texel buffers, storage buffers and images with atomics, compute, arrays and 3D, formats, separate samplers, draw parameters, clip distances) and Impeller's text-shadow cache keyed by content; packaged for every platform, published by the owner.
- s2h4: Enlighten to completion (materials, probes, the shadowed-light pass, all 30 scenes against the oracle, the renderer contract).
- Agents run up to three at a time.

## Next

- S2d L2 onwards, the S2 renderer, once mcsm9 is released; it also carries Enlighten's shading (the contract s2h4 writes) and the intro cut's footsteps (visibility-driven pose updates).
- Re-prune the docs after S2.

## Open for the owner

- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
