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
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten's solver (`mcsm_enlighten`: loader, input lighting, solve, bounce, probes, within tolerance of the exe and under its 4 ms budget with two or more workers) is on main; S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c (playback) has started and S2d (the look) is in research; see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is at the latest restructure landing; it is pushed to origin after every gate.
- S2's live slice: `$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201` at e055755b.
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs, with snapshots every 15,000 frames so checks run in chunks of at most about ten minutes; it holds through the whole restructure.
- Engine release: `engine-deb287481e3c-mcsm8` (`third_party/flutter_engine/RELEASE`).
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- s2c1: S2's Lua exe profile (identical to Minecraft2.exe on a 38-section probe) and the slice-free engine bindings; rebasing to land.
- s2d1: S2d phase 1, research and design for S2's look (materials and SM5 shaders, lightmaps, probes, the frame).
- Agents run up to three at a time.

## Next

- S2c: the treasure room playing headless on S2's own Lua to the first choice, its event log matching the oracle's (the work order is in docs/areas/s2.md).
- Engine release mcsm9 with the second performance run (see [goals](goals.md)): Impeller's text-shadow cache keyed by content.
- Re-prune the docs after S2.

## Open for the owner

- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
