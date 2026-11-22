---
name: goals
description: Open goals for mcsm — prismarine (the generic toolkit and engine, first after the episodes, after a pause for design), production after it (the slice merge, a launcher and common UI, streamed assets at cuts and scene swaps), the slice clean-up (branch tables, audio pools, the whole renderer merge), the S2 port, 60 fps, the restructure and re-prune, S2-style menus, one engine for both seasons, smooth transitions, another perf run, the editor
type: project
---

# Goals

Open goals, roughly in the order they are expected to be worked on.
What is in flight right now is in [state.md](state.md).

## Restructure now, re-prune after S2

- Reconcile the project before the S2 port: curated docs and memory, private material out of the public tree, small single-purpose code files under a gate-enforced 1,000-line limit, short comments, faster landings.
- The phases and their checks are in the [restructure design](../superpowers/specs/2026-11-02-restructure-design.md): 1 privacy, 2 docs (2a memory and areas, 2b formats, 2c quirks, specs, research), 3 lint and gate, 4 code splits, 5 comments.
- S2 research that touches no shipped code (the Enlighten package, harness tracing, reader research) runs alongside.
- After the S2 port, prune the docs again, before the mod and editor work; the hard limit may drop to 800 lines then.

## Season 2

- Port S2 as faithfully as S1, following the approved [roadmap](../superpowers/specs/2026-11-02-s2-roadmap-proposal.md): S2a readers and the treasure-room slice, S2b harness (done), S2c playback, S2d look, S2e audio, S2f menus, S2g widen, S2h Enlighten.
- S2a code that touches shipped packages waits for the restructure's code phases.
- See [docs/areas/s2.md](../areas/s2.md).

## One set of shaders for both seasons

- S2 ships its effects as precompiled permutations (186 effects × static and dynamic feature bits, plus 486 node-compiled material CRCs; 68,865 distinct programs), so a translated slice's shader count grows with every combination it draws.
- Fold them back: each effect written once as a shader with its features as flags (compile-time defines for the combinations a slice uses, or uniform branches where measured cheap), proven against the translated permutations by differential tests on random and captured inputs; materials generated from their node graphs if T3MaterialData carries enough of them.
- S1's hand-ported .fmat shaders become the S1 effect set of the same framework, so both seasons share one look pipeline and the shader count is bounded by effects and materials, not combinations.
- Graphics end up in standard, extensible formats, not mirrors of the exe's tables (owner, 2026-11-04): glTF 2.0 meshes and scenes; glTF materials with KHR extensions where they fit and one extension of ours for what has none (lightmaps and their UV set, Enlighten, glow, the toon outline); standard images; readable GLSL effects referenced by name. The renderer reads those; the exe's layouts and the translated DXBC remain the test oracle that proves the readable form draws the same picture. Our own formats stay where no standard exists (flows, chores, routes, snapshots).
- The [design](../superpowers/specs/2026-11-07-s2-native-graphics-design.md): measured (a material's own code is about 50 of a lit shader's 1,200–1,500 instructions), so Mesh becomes one flagged effect plus glTF materials and a few surface functions.

## 60 fps on the reference Mac

- Every scene of every sliced episode holds frame time ≤ 16.7 ms at p99 and max (not p50) on the reference M2 Pro, measured per scene on a quiet machine with the scene benchmark.
- Memory stays bounded through a whole episode, with no growth per scene change, well below the point where the machine swaps.
- The 2015 original ran comfortably on the hardware of its time, so a cost far above what that engine needed is waste to fix at the root.
- Performance work reads what the AOT compiler produces for hot paths and reports bytes allocated per frame and GC time; data-oriented layouts and SIMD where measured to pay, bit-identical to the scalar reference.
- The measure of thread separation is the player's sim reaching headless IPC.
- What is still over target is listed in [docs/areas/perf.md](../areas/perf.md).

## Another performance run

- After the shadow and glow landings of 2026-10-31, run a fresh per-scene measurement against the 60 fps goal on a quiet machine, then fix structural causes in the heavy scenes, frames byte-identical.

## Prismarine, first after the episodes

- Once every episode plays free of known issues, before anything else that waits for that point (owner, 2026-11-21): the generic parts of our Flutter work and engine, those not specific to Minecraft: Story Mode, move into their own repository, prismarine (`~/prismarine`), our game toolkit and engine.
- What moves is decided case by case; mcsm keeps what is specific to this game and builds on prismarine.
- Work pauses before it starts (owner, 2026-11-22): prismarine is mostly design and decisions taken with the owner, so it begins as a conversation, not as agent work.

## Production, after prismarine

- After prismarine (owner, 2026-11-22), everything is made production grade:
  - the slice clean-up and the one slice for the whole game (below);
  - a launcher and one common UI for the whole game, both seasons, plus prismarine's own UI for the debug tools;
  - cut and scene swaps without hitches, with assets streamed in ahead of the cuts and scenes that need them rather than loaded in the switch's hold.

## Slice clean-up and restructure, before the merge

- Before the slices are merged into one (owner, 2026-11-21): clean up and restructure what a slice holds and where, decided case by case; the measures are consistency and the player's experience (UX).
- Branch tables for every episode, S1's included: the slicer makes each episode's static table (its choices, the keys they set, the conditionals that read them and the variants each case plays; [branches](../formats/port/branches.md)) as a cooked output beside the slice, and the episode check adds the runs' coverage to it, as it does by hand today.
- Audio pools: a slice's sounds cooked into pools, so a scene's audio loads in a few large reads.
- One renderer, merged entirely (owner, 2026-11-21): first a survey of every difference between S1's and S2's rendering paths, then the two renderers merged in their entirety, so both seasons draw through one path; S1's cooked pools and texture arrays come with it (S1 slices cook only their programs today, its draws reading the glTF meshes and PNG textures as they are, [pipeline](../areas/pipeline.md)).

## One slice for the whole game

- Once every episode plays and is free of known issues (owner, 2026-11-20): merge the per-episode slices into one, each shared asset (meshes, textures, clips, sounds, programs) converted and stored once, the episodes' boots, resource sets and scenes kept as they are, so the game runs from one tree instead of one slice per episode.
- Until then each episode keeps its own slice, as now.

## UI and UX, after the episodes

- A UI/UX phase follows once every episode is brought up (owner, 2026-11-20).
- One S2-style menu system serves both seasons; until then new settings go in the F1 panel, stored as the game stores its prefs, so the later menus can take them over.
- A choice flowchart per episode in the style of Detroit: Become Human's (owner, 2026-11-20): the choices taken, the branches they open and the scene and cutscene variants each leads to, drawn from the branch tables each episode's bring-up records ([testing](../areas/testing.md) "The episode check").

## One engine for both seasons

- After S1 and S2 are both playable, unify them: one runtime, one renderer and one handling path. The renderer merge (owner, 2026-11-08): S1's flutter_scene look and S2's exe-pass renderer become one, so both seasons run and are edited in one maintainable way; it is done entirely in the slice clean-up, before the slices merge (above).
- S1's data, its UI included, is converted to S2's formats where they differ, not the other way round.

## Smooth transitions (a mod)

- The shipped game snaps at many cuts and chore hand-overs; the port keeps them, and the quirk notes list them.
- A later, opt-in mod eases placement discontinuities at presentation only (detect a jump on a frame with no cut, ease it over a few frames, or hold a cut until blocking settles), so the sim stays exact and the mod can be switched off.
- Design it through brainstorm → spec when mod work starts.

## A Vibrant Visuals look (a mod)

- A later, opt-in look modelled on Minecraft's [Vibrant Visuals](https://minecraft.wiki/w/Vibrant_Visuals) (owner, 2026-11-04): physically based block and character materials (colour, metalness, emissive, roughness, normal or height maps), directional sun and moon light with shadows, volumetric fog and light shafts, water reflections, emissive blocks as lights, bloom and colour grading.
- It builds on the standard formats of "One set of shaders for both seasons": another effect set over the same glTF scenes and materials, chosen by an option, so the faithful look stays the default and untouched.
- Design it through brainstorm → spec when mod work starts.

## Editor

- A far-future editor for chores and gameplay with good UX.
- Keep every format readable, editable and writable back (typed JSON, flow, glTF, Lua source or bytecode with its decompiled view).
- All game assets editable, Enlighten's `.bin` data included (owner, 2026-11-07), after every S2 episode plays with no major glitches: natural forms where they exist, a documented layout for solver arrays.
- Edited or decompiled Lua is checked for equivalence with differential traces against the original.
