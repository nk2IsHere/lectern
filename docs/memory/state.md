---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-08)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- S1 is done: all eight episodes play from a new game to the main menu, and every reported bug is fixed or proven faithful.
- The restructure ([design](../superpowers/specs/2026-11-02-restructure-design.md)) is done: docs, lint, every package group split and commented; the size and comment checks are strict everywhere, and the oracle harness reads its addresses from per-exe data files.
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten is complete short of shading (materials, probes, the shadowed-light pass, all 30 scenes within tolerance of the exe; the renderer contract in docs/formats/s2/enlighten.md; probe-heavy scenes over the 4 ms budget, left for the perf runs); S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c is done: the treasure room plays headless on S2's Lua from its debug start to the scene's end on all four branches, with every chore, line, voice, sound and the save's event log on the exe's frame, except footsteps, which wait for the renderer's visibility-driven pose updates; S2d (the look): the treasure room draws in the realtime player with S2's own renderer on the exe's translated shaders (87 of 90 acceptance frames at s = 1.000 ± 0.005), in real time at about 63 fps at p50 on the reference Mac with the fast shader form (p95 over budget from UI-thread work); every one of S2's 68,865 shaders compiles; the engine phase shipped as mcsm9; S2e (audio) is done (FMOD 1.09 in both mixers); see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is pushed to origin after every gate.
- S2's live slices: the treasure room (`$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201`, with the UI and logic scenes S2's Lua adds) and the whole episode (`ep201`), both at the latest main with native graphics (glTF meshes and materials, KTX2 textures, GLSL shaders); each one's `RESLICE_COMMAND.txt` names its commit. A slice from a main needs a player from that main.
- S2c reference for "unchanged" checks: `$MCSM_DATA/reference/s2c/current` → s2c4 (the treasure room's four branches to the scene's end against the S2 oracle).
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42.
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/6b38a813/` (see [testing](../areas/testing.md)).
- Regression corpus baseline: 6b38a813, 32 runs, with snapshots every 15,000 frames.
- Engine release: `engine-deb287481e3c-mcsm9` (`third_party/flutter_engine/RELEASE`).
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- Ep201 in the player: a new game draws from the menu's start through the recap and the treasure room into BeaconTown's free walk; S2's music plays; the picture letterboxes. The recap matches the exe's frames (sky, clouds, camera, disclaimer card, subtitles with their box and typing, the fades), as does the treasure room's tutorial notification; BeaconTown keeps its day sky after the treasure room closes.

## Next (in order)

- Ep201 playable in the player, scene by scene: BeaconTown and the caves are captured against the exe's frames to CaveWonders' free walk (credits, glyphs, text colours, local lights' shadows, texture swaps, posed culling, hint dots, the struggle block and the station camera fixed); left there are S2's particles, the free walk's stripe shadows and the save and loading overlays ([s2](../areas/s2.md) "Open items"); then CaveWonders' drive and on.
- S2 performance (owner, 2026-11-09): the heavy shots to a steady 60 pictures a second (on perf-title: BeaconTown from 383.4 s holds 77.5–78.5; the title shot's ~3,000 draws and 855 skinning dispatches show 43–48, its build (~17 ms with encoding), record (~13 ms) and GPU (~16 ms) each near a frame: next the kept draws' plans and the codec on the build isolate, draws not kept and the dispatches on the UI, and the GPU's draw count); S2's scene loads follow the exe's background loads (the switch into BeaconTown holds 73 ms instead of 4.6 s, its add in the treasure room 1.0 s instead of 2.2 s, the black hold before the recap 1.8 s instead of 3.0 s); left are BeaconTown's add, which the exe spreads over ~10 s, and the recap's own warm-up in its hold. S2's shaders ship compiled to metallib once Ep201 is resliced; the owner then checks the recap's motion blur in play.
- The translated programs `not_native.txt` lists: the particle effects' sampler sets, FX_PostColor's unchecked feature mixes (radial blur, levels, other tonemaps), HBAO's reconstructed normals.
- S2g: the caves' fights against the exe's reference `cw3` ([spec](../superpowers/specs/2026-11-04-s2g-ep201-design.md) "Next"); the NavCam lag's trace.
- After S2 plays: fewer shader variants (features that only change values become uniform branches), all assets editable (Enlighten's data included).

## Open for the owner

- S1's additive animation weights: S2 found the exe blends them with the slerp formula; switching S1 would move its corpus and D1 at float level.
- Old agent scratch in data/work/coordinator/agents (about 14 GB: perf2, engine7, perf4, perf3).
- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- Whether to add a Render Quality entry to a menu and port S1's level-1 frame (both open; S1 has neither).
- A physical-pad check on the owner's machines.
