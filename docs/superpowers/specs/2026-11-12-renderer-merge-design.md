# One renderer for S1 and S2

Status: design (2026-11-12). The coordinator builds it; no agents.
This is phase R2 of [our own renderer](2026-11-11-own-renderer-design.md), designed in detail, with the carry-overs from R0–R3 placed in it.
Decisions: [the same picture, our own way](../../memory/decisions.md), [graphics in native, editable formats](../../memory/decisions.md), [quality settings](../../memory/decisions.md), Metal and Vulkan only.

## Why

- S1 draws on flutter_scene's scene graph: the player binds agents to nodes (`apps/mcsm_player/lib/src/binding/`), `LookBinding` writes each node's TtMesh constants every frame on the UI isolate, and flutter_scene's encoder, patched 30-odd times, records S1's passes (TtShadows, glow, depth of field, FX_PostColor, SMAA; [look](../../areas/look.md)). That is ~13,000 lines in `mcsm_look_scene` and the player, plus the vendored engine.
- S2 draws through its own frame builder (build isolate), plan codec and runner over the slice's GLSL effects, cooked pools and arrays (~23,600 lines).
- So there are two ways to draw a mesh, two shadow systems, two post chains and two particle and text paths. Each speed or quality gain lands in one season only, and S1 keeps a GLES fallback that the renderer's design drops.

## The shape

S1 moves onto S2's machinery. S2's half is the newer one, proven against the exe and already shaped like the design: build isolate, kept draws, rows, GPU culling, cook. S1's half shrinks to an effect set and a pass list. The shared parts lose their `S2` names as they become shared, not before.

- **One frame source.** `S2FrameSource` and its runtime implementation (`mcsm_game` `S2RuntimeFrameSource`) already read the shared runtime: agents with keys, world, visibility, meshes, bone palettes, text and texture swaps. S1 reads the same source.
  - S1's meshes come from its agents' keys, as its scene binding finds them today (render scales, alternate meshes, Location Info re-parenting).
  - Its bones come from its skeletons, in the palette order its rig GLBs name.
  - Where S1's binding does something the source lacks, the source gains it for both seasons.
- **One build isolate, one codec, one runner.** S1's frames are built on the build isolate from a replica, as S2's are. The plan types, the codec, the runner, the block stores and the pulled tables are shared unchanged.
- **Two builders over shared parts.** Each season has a frame builder: S2's is today's; S1's is new.
  - S1's builder emits S1's pass list as plan passes: the G-buffer; the per-caster shadow atlas (instanced across tiles); the occlusion filter; the main passes with S1's four-light forward shading; outlines; glow; depth of field; FX_PostColor; SMAA; particles; world text; UI scenes.
  - Its constants come from `mcsm_look`'s S1 maths, which is pure Dart already: `LookFrame`, light selection with fade and hysteresis, `materialParams`, the shadow fits, the occlusion filter, glow and post keys.
  - The two builders share what is not the exe's per-season procedure: kept draws and rows by agent keys, mesh resources, skinning in one dispatch, UI views, the targets' allocation.
- **S1's effects as GLSL programs.** The 14 `.fmat` materials and the `tt_*` shaders become an S1 effect set beside S2's `effects/`, readable GLSL in the same framework: named blocks, `TEX(n)` and the `PULLED` vertex form from the start.
  - S1's surfaces are few (TtMesh's opaque, additive, blended and blended-with-depth forms, outlines, particles, text), so S1 has a handful of programs with materials as data. That is the model R1 wants for S2's Mesh.
  - The cook compiles them per slice into `cooked/`, as it compiles S2's pulled programs; no app rebuild is needed for an effect edit.
- **S1's slices cooked.** `mcsm cook` takes S1 slices: their glTF meshes into pools (S1's GLBs are float glTF already), PNG textures into arrays, S1's material keys (from the agents' props through `AgentLook`) into material records. S1's slices keep their editable form unchanged.
- **Fidelity.** S1's picture must stay S1's: D1 and the capture sets, old | new.
  - The arithmetic of S1's shaders is kept where it can be, so many frames stay byte-identical.
  - Where vertex pulling or float order moves bits, the new frames are compared within the S2 compare tolerance, and then D1 is re-taken once with the new renderer, as the parent design says.
  - Game state is untouched: the corpus, D1's events and audio, and the route fingerprints stay as they are.

## Phases

Each phase lands through the gate. The old S1 path stays the default and selectable until M4 removes it.

1. **M0, inventory.** For D1's frames and the heavy S1 scenes (TownFair, the recap, WildernessTile, EllieWitherstorm, MagnusCourtyard), list each frame's passes, draws, programs, constant blocks and targets (`MCSM_DRAW_CENSUS`), plus S1's per-object constants and where each comes from. Output goes in `research/2026-11-12/merge/`. It fixes the pass list and the effect set's blocks.
2. **M1, S1's effects and cook.** The S1 effect set in GLSL; `mcsm cook` on S1 slices (pools, arrays, material records, the compiled programs). This is checked by the cook's own checks (meshes' triangles and the arrays' layers as the slice has them) and by a differential render of each program against its `.fmat` form on the same inputs.
3. **M2, S1's builder and source.** The frame source over S1's runtime, S1's builder and `s1_route_plan` (the headless plan, as `s2_route_plan`). Each pass is checked as it lands, in the player behind `--renderer=new`, by captures of its targets against the old path's (G-buffer first, then shadows and occlusion, then the main passes, then post).
4. **M3, the whole frame.** Particles, world text, UI scenes, the cursor and overlays, held frames (RenderDelay), captures (`--record-frames`, the capture sets), the F-key debug views the old path has. D1 and the capture sets old | new on Metal and on Vulkan (the workstation's RTX, and the UHD 620 laptop as the low end).
5. **M4, the switch.**
   - The new path becomes S1's default, and D1 is re-taken if it moved (said in the landing).
   - Removed: S1's old path (scene binding nodes for drawing, `LookBinding`, TtShadows, TtGlow, post, instancing, the `.fmat` materials) and the GLES fallback.
   - flutter_scene stays only for what the player still uses outside 3D drawing, if anything.
   - Shared types drop their `S2` prefix (`FramePlan`, `FrameRunner`, `FrameSource`), and the docs' areas merge: look and s2's renderer sections become one renderer page.

## Carried in from R0–R3

- **Quality settings, the rest.**
  - HBAO off becomes a setting with no program variants. The Mesh effect's AO term is `min(1 − texel, 1)`, so leaving HBAO's passes out and binding the HBAO target cleared to zero gives the same arithmetic as the programs without the HBAO bit. HBAO's lower presets (1–2 at full size, 4 at quarter size with 2 × 2 layers) are passes of our own, checked against the exe where the oracle can set the pref.
  - The renderer reads the game's own prefs each frame (the ones S2's Options menu sets); the F1 panel offers the graphics options live through them.
  - S1's Render Quality joins the same options with M3.
  - Done before M0 (small, independent).
- **The NVIDIA baseline.** The free walk's replayed plan on the workstation's RTX under Vulkan, per-pass GPU times (timestamp queries in the runner, Nsight for counters), beside the Mac's. Done before M2, so S1's passes are measured on both from the start.
- **R1, our own lit geometry for S2.** One Mesh program per lighting key with materials as data, then the lighting split from the material (the parent design's R1 and texture model). It comes after M3: S1's effect set proves the materials-as-data form and the runner's texture model first, and R1 then has one renderer to land in.
- **The skinned cascade rows** (as rows their maps differed): traced when the cascades are next touched (R1 or S1's shadows in M2).

## Risks

- **S1's frame on the build isolate.** S1's look runs today on the UI isolate's replica. On the build isolate, its inputs (Lua's light composer results, LightEnv probes, chore texture values) must be in the replica the build isolate keeps. M0 lists them, and anything missing becomes part of the snapshot both replicas apply.
- **flutter_scene behaviours S1's picture depends on.** These include P1's draw order among equal-depth surfaces, its blend and depth state defaults, and the joint texture's precision. The M2 captures find them per pass, and each is written down where the new path reproduces it.
- **The GLES-only machines.** They lose S1 at M4, as decided. The player says so at start.
