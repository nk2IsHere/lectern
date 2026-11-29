---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-25)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)).
- The owner's playtest of S2's Ep203–205 (2026-11-21/22, 127 notes) and the fix phase that followed ("phase 0") are closed: every note is fixed, proven faithful (a quirk in [docs/quirks](../quirks/README.md)), or recorded as an open item in its area doc; the owner's wishes went to the private wishlist.
- Along the way: an S1 regression sweep of all eight episodes against GameApp.exe at a fixed 1/30 s (render-to-texture views, camera Exclude Agents, Render 3D Alpha, stage duplicates, screen overlays, the glow mask's MAX blend, the texture light keys restored); Ep201's unplayed parts played against the exe (branch table 33 runs).
- prismarine, the toolkit at `~/Desktop/prismarine`, holds every generic part of mcsm. All migration steps of its split design are merged, and mcsm uses prismarine through a pin. D1 stayed byte-identical at every step.
- Audio runs on prismarine's audio engine (`prismarine_audio`, `prismarine_audio_out`); mcsm keeps the FMOD bank adapter and the Telltale bridge in `mcsm_audio` and has no mixer crate of its own ([audio](../areas/audio.md)). The parity sets stayed bit-identical.

## Live data

- `main` is pushed to origin after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every live episode: the seasons `s1` and `s2` and each episode beside them (`ep101` … `ep108`, `adv_forestTreehouse`, `ep201` … `ep205`, `adv_orderHallTreasureRoom201`), each an overlay with its `metadata.yml`; the player and every tool read it through `sliceFile` ([pipeline](../areas/pipeline.md) "The game folder"). A refresh goes through `mcsm game copy` and `mcsm game take`, a remake through `mcsm game remake`.
- S2's episodes: Ep201–205 and the treasure room, native graphics throughout (Xara's house's material native since 2026-11-22); Ep203–205's clips grafted and programs refreshed 2026-11-22. Branch tables cooked into each episode's `cooked/branches.json` (S1's too); with the runs' coverage in `$MCSM_DATA/evidence/branches/ep201–205.json`.
- S1's episodes (ep101–ep108, `adv_forestTreehouse`): remade at main through `mcsm game remake` (2026-11-25). Each episode's `metadata.yml` lists how it was made (`provenance:`, the commit of each step); an episode from a main needs a player from that main.
- D1 reference: `$MCSM_DATA/reference/d1/3e96d652/` (the game folder's treehouse, S1's skinned draws skinned once a frame; a frame may differ on up to 64 pixels of edge noise).
- Regression corpus: every run has its baseline at acbc355c (2026-11-27), after a check against 5a2c9fd2 found only footstep events named by their path since fb349d58 (17 runs, events alone; camera, agents, dialog, audio, poses and scene the same). Agents run no corpus. One big run follows the end of a phase of agents.
- Engine release: prismarine1 (`third_party/flutter_engine/RELEASE` of the pinned prismarine): mcsm11's patches plus the Dart old-space compaction at switch holds (dart/0003, 0029, flutter_gpu G16 and G17) and the prismarine names of the exports and flutter_gpu (0030, dart/0004). The player compacts at switch holds and writes the heap figures to the run trace on it.
- CI: paused; the local gate is the only check. The gate starts a short macOS player test, so it waits while the owner plays.

## Decided follow-ups, done (2026-11-23)

- S2's reticle keeps the exe's verb-gap behaviour; "keep the selection between two verbs" is an F1 option, off by default (the game's prefs, `Reticle - Keep Selection In Verb Gaps`).
- Additive animation weights scale by the slerp from the identity in both exes (GameApp.exe 0x675830, traced and checked at runtime; [chore-values](../formats/telltale/chore-values.md) "Additive weights"); S1 and S2's skeletons now use it, so the D1 reference and the corpus were remade.

## Where performance stands (the owner's Ep205 route, the 16 GB Mac in swap; [perf](../areas/perf.md))

- Memory: the leaks of the playtests are fixed (the Enlighten duster buffers, closed scenes' pipelines, memos and clips, the autosave's bundle copies, unread material data, released GPU buffers waiting for finalizers, other scenes' cooked pools); footprint median ~4.9–5.1 GB and peak 7.3–8.0 against 5.2–5.3 and 8.6–8.7 before the last round, 33 GB before the first. The run trace logs memory once a second.
- Switch holds: the owner's 3–6 s stalls were paging; on today's main a scene switch holds about 1–1.5 s (mostly the open's own sim ticks) and cuts a median ~60 ms; the run trace times every hold (`switch` events).
- The snapshot shadow is a development tool that costs ~0.8 GB; playable builds won't run it ([decisions](decisions.md)).

## Next (in order)

- mcsm as a prismarine project ([plan](../superpowers/specs/2026-11-24-prismarine-project-plan.md)): track A is done; track B (one renderer) has S1's cook, its pulled passes (every pass that draws S1's meshes pulls from the game folder, and S1's plain mesh path is gone: D1) and the one builder's folds 1–3b landed, the shared parts on our own program set (the camera maths, render scale, overlays, cursor, both seasons' texts, S1's particles, kept draws, the grading, the depth of field's prepare and SMAA's edges: B2–B8, F1), S1's cooked layout as S2's (D2); one `FrameBuilder` over a season's pass set (C1: `EffectPasses`, `LookPasses`), both walks keeping an agent's batches while its keys hold, both skinning batches on one set of books, and the builder's generic parts in `prismarine_frame` (G2); S2's main pass drawn pulled through the merged Mesh programs (G1.3–G1.5, the owner taking its GPU cost to be cut afterwards; on the workstation's RTX it costs next to nothing) ([spec](../superpowers/specs/2026-11-24-one-builder.md)); track C (one game folder) is live, the old slices and the content store deleted; track D has prismarine's `current` asset steps, `mcsm game` and the player's `game` step (`mcsm game update`) landed, all nine of S1's slices remade at main through it, and a fresh Linux computer making S1 from the installs file for file as the Mac's (D4, 2026-11-29; S2 on 2026-11-26); S2 was remade whole at main after the capture comparisons favoured the remake (2026-11-26).
- Open items worth a later round, each in its area doc: the scene open's sim ticks (Lua, the autosave's set copies, clip loads), the end-of-episode key art's listing speed, the build isolate's per-light kept slots, S2 overlays on the wall clock (designed in [s2](../areas/s2.md)), Ep205's remaining playtest notes marked open.

## Open for the owner

- A hand check of mouse aiming, and a physical-pad check, on the owner's machines.
- Decided 2026-11-23, recorded here so they aren't asked again: the private repo stays local for now (no GitHub remote); the Windows VMs' password is left as it is (the VMs listen on the workstation's localhost only); VM 1 and VM 3 are already gone, VM 2 (the Windows build VM) stays.
