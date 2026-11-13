---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-12)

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
- Regression corpus baseline: 3b3fbfd6, 32 runs, with snapshots every 15,000 frames.
- Engine release: `engine-deb287481e3c-mcsm10` (`third_party/flutter_engine/RELEASE`).
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- Ep201 plays in the player from a new game to the menu reset; the owner's first playtest (2026-11-11, to before the gauntlet: "no game breaking bugs") was fixed overnight: crowd extras' shared skeletons (T-poses), S2's mirrored movers, the pause menu, block placing, Text2 Shrink To Fit, macOS pointer travel across mouse-look warps, culling by the render object's union box, drawing at the window's resolution, the cave reverb, snapshot automation, quad samples, footsteps, RenderDelay-held frames; about fifteen notes proved faithful (quirks). The live ep201 slice is at 743b0de6, its depth reduction and own programs (batched skinning) refreshed from a1e403c4 (no reslice: `s2_effects_refresh --only`).
- Our own renderer ([design](../superpowers/specs/2026-11-11-own-renderer-design.md)), built by the coordinator: one GPU scene for both seasons, change-driven rows, GPU culling, a cook step over the editable slice; Metal and Vulkan only. S2 is on it (R0–R3: the cook, kept draws and rows, the G-buffer and unskinned cascade casters culled on the GPU from the slice's cooked cache, pixel-identical on the free walk). Now the S1–S2 merge ([design](../superpowers/specs/2026-11-12-renderer-merge-design.md)): S1 onto S2's builder, runner and cook. S1's whole frame is on it behind `--renderer=new` (meshes, shadows of every type, glow, depth of field, PostColor, SMAA and FXAA, particles, outlines, texts, and the UI scenes and recap scenes as layers over the shown one; plans on the build isolate; the scene hosts load no meshes): D1 and every episode's route frames 98–100 % within 8 levels of the old path (Ep106's glowstone lamps brighter, the old look's emissive clamp). Every live S1 slice has its programs cooked. In real time Ep101 runs at the old path's median (frame gap p95 about 13 ms against 8.4); on Vulkan (the workstation's RTX) D1 matches the old path. M4 is in: the old flutter_scene look is removed, the renderer draws every frame of both seasons, and the player refuses GLES; the engine's own GLES fallback goes with the next engine release. Graphics options are the game's own prefs (S2's Options menu, the launcher, the F1 panel): HBAO Off to Ultra, depth of field (its default following the render size), bokeh. At the owner's 3600 × 2074 the free walk is 12.1 ms of GPU work a frame on the M2 Pro (8.7 with HBAO off) and 4.9–5.7 ms on the workstation's RTX 4060 Ti ([perf](../areas/perf.md)).

## Next (in order)

- The S1–S2 renderer merge, M0 to M4 ([design](../superpowers/specs/2026-11-12-renderer-merge-design.md)); with it HBAO's lower presets (the exe's 1× and 2 × 2 paths), per-pass GPU timestamps for both backends (engine batch), and our own lit-geometry shader (R1) after M3.
- Ep201's remaining known differences ([s2](../areas/s2.md) "Open items"), then CaveWonders' drive and the episode's end against the exe; the dump-23 picture stall if it recurs (the run trace now names the stage).
- The next engine batch gathers in [engine](../areas/engine.md) "Open items" (stencil views, release encoder labels).
- After S2 plays: all assets editable (Enlighten's data included).

## Open for the owner

- Ep201's slime-dive choice: keep the selection while the reticle sits between two shown verbs (a change from the exe, Q-ui-s2-reticle-verb-gap)?
- A hand check of mouse aiming on the new build (macOS pointer travel; unattended runs can't move the pointer).

- S1's additive animation weights: S2 found the exe blends them with the slerp formula; switching S1 would move its corpus and D1 at float level.
- Old agent scratch in data/work/coordinator/agents (about 14 GB: perf2, engine7, perf4, perf3).
- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- S1's Render Quality entry and level-1 frame: now part of the quality settings (S2's decided; S1's with the renderer merge).
- A physical-pad check on the owner's machines.
