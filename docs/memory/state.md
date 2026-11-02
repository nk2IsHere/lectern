---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-02)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- S1 is done: all eight episodes play from a new game to the main menu, and every reported bug is fixed or proven faithful.
- S2 has started: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done, and its implementation phases E1–E3 are in progress; see [docs/areas/s2.md](../areas/s2.md).
- The project is in the restructure ([design](../superpowers/specs/2026-11-02-restructure-design.md)): refactor1 (season as a parameter, first file splits) and phase 1 (privacy) have landed; phase 2 (docs) is in progress.

## Live data

- `main` is at the latest restructure landing; it is pushed to origin after every gate.
- Live slices in `$MCSM_DATA/converted/s1/slices/` (each with a `.prev` copy): ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs; it holds through refactor1 and the docs landings.
- Engine release: `engine-deb287481e3c-mcsm8` (`third_party/flutter_engine/RELEASE`).
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- doc2a: memory and area overviews (this page).
- doc2c: quirk and known-difference files with stable IDs, specs trimmed to decision records, plans/reports/research moved to the private archive.
- s2h2: Enlighten loader, input lighting and solver in Rust (`mcsm_enlighten`), plain float maths within tolerance.
- Agents run up to three at a time.

## Next

- Phase 2b (formats: tag legend, narrative out, splits) once s2h2 has landed its `enlighten.md` changes.
- Phase 3 (lint and gate: size, comments, docs), then phase 4 code splits by package group, then phase 5 comment cleanup.
- Then S2a: readers (T3Texture v9, D3DMesh v45, CSPK2, T3MaterialData), the new flow nodes and the `adv_orderHallTreasureRoom201` slice.
- The second performance run (see [goals](goals.md)) at a sensible point before or during S2.

## Open for the owner

- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
