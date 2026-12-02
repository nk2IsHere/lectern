---
name: goals
description: Open goals for mcsm — the UI, HDR output next, mods not compiled into the player, production (a launcher and common UI, streamed assets at cuts and scene swaps, audio pools; the game stays a folder of overlays), the S2 port, 60 fps, the restructure and re-prune, S2-style menus, one engine for both seasons (runtime and data; the renderer is one), another perf run, the editor
type: project
---

# Goals

Open goals, roughly in the order they are expected to be worked on.
What is in flight right now is in [state.md](state.md).

## Re-prune before mods

- The restructure is done (2026-11-02 to 11-24); before the mod and editor work, prune the docs again; the hard limit may drop to 800 lines then.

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

## Production, next

- prismarine, the toolkit of the game's generic parts, is done (2026-11-29: the [plan](../superpowers/specs/2026-11-24-prismarine-project-plan.md)). Next everything is made production grade (owner, 2026-11-22):
  - the audio pools (below);
  - a launcher and one common UI for the whole game, both seasons, plus prismarine's own UI for the debug tools;
  - cut and scene swaps without hitches, with assets streamed in ahead of the cuts and scenes that need them rather than loaded in the switch's hold.

## Audio pools

- A slice's sounds cooked into pools, so a scene's audio loads in a few large reads. The rest of the slice clean-up is done: branch tables beside every episode, S1's included (`cooked/branches.json`), and one renderer for both seasons (2026-11-29, the [one builder](../superpowers/specs/2026-11-24-one-builder.md)).

## Overlays, not one slice

- The game stays one folder of overlays (owner, 2026-11-29): each season holds each path once and an episode holds what differs from its season ([one game folder](../superpowers/specs/2026-11-25-game-tree.md)). The merge of every episode into one slice is dropped for good; shared assets are deduplicated within a season by the overlays, and the seasons share almost nothing.

## Overlays packed into archives

- Each overlay can be packed into one archive (zip), and packed is the default for a shipped game, as CryEngine's `.pak` files are (owner, 2026-12-01; after streaming and HDR output): the game folder then holds a season's and each episode's archive beside their `metadata.yml`, and the lookup reads through them as it reads folders today; an unpacked folder stays usable for development and mods. Designed in the [overlay archives spec](../superpowers/specs/2026-12-02-overlay-archives-design.md) and decided by the owner (2026-12-02, [decisions](decisions.md)); its [plan](../superpowers/specs/2026-12-02-overlay-archives-plan.md) has the steps.

## One UI in Flutter

- Every menu, interaction and presentation scene of both seasons drawn by Flutter in S2's look, as the game's launcher, save screen and settings too; the game's Lua keeps every rule; edits to the game live in the first mod overlay (owner, 2026-11-29: the [design](../superpowers/specs/2026-11-29-flutter-ui-design.md) and its [plan](../superpowers/specs/2026-11-29-flutter-ui-plan.md)).
- A choice flowchart per episode in the style of Detroit: Become Human's (owner, 2026-11-20): the choices taken, the branches they open and the scene and cutscene variants each leads to, drawn from the branch tables each episode's bring-up records ([testing](../areas/testing.md) "The episode check").

## HDR output

- The picture to HDR displays (owner, 2026-11-30): macOS EDR and HDR10 swapchains on Windows and Linux, the renderers' tone mapping made HDR-aware (S2's filmic curve, S1's look extended), the UI at paper white, a peak and brightness setup beside the brightness screen; SDR output stays as it is. Designed through brainstorm and spec before work starts.

## Mods with screens and logic

- After the UI: runtime mods as decided (decisions.md "Code in mods, two tiers"): a mod's Lua over PrismUI and the game's API, its screens as `rfw` files bound to the UI model, its assets and precompiled shader bundles as overlay files, all working in the shipped app; build-time mods for Dart packages compiled into the app.

## Mods not compiled into the player

- Build-time mods (today `mods/ui` and `mods/hdr`, decisions.md "Code in mods, two tiers") are Dart packages compiled into the player and registered statically when it starts: every build carries every such mod's code, and adding or removing one means building the player again; the game folder's pointer only turns a compiled-in mod on or off (owner, 2026-12-02: "definitely a problem", with no good solution known yet).
- Later: a way for such mods to come and go without a player build (candidates to weigh then: more of a mod's work in the runtime tier, a mod compiled against a stable player API and loaded as a separate isolate group's kernel, a plugin boundary in prismarine), designed through brainstorm → spec.

## One engine for both seasons

- After S1 and S2 are both playable, unify them: one runtime and one handling path. The renderer is one since 2026-11-29: both seasons draw through one builder, our own programs and one pulled path.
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
