# One frame builder

Status: plan, rewritten 2026-11-26. Step B3 of the [prismarine project plan](2026-11-24-prismarine-project-plan.md),
after [S1's cook](2026-11-24-s1-cook.md). The coordinator does the work itself.

## Where it stands

There are still two frame builders, both in `packages/mcsm_look/lib/src/render/builder/`:

- S2's `FrameBuilder`: 52 files, about 16,000 lines. It runs Minecraft2.exe's groups in order: collect, skinning,
  local shadows, dusters, G-buffer, depth, HBAO, cascades, light grid, main, post, UI.
- S1's `TtFrameBuilder`: 16 `tt_*.dart` files, about 6,100 lines. Per scene it makes the render textures, the
  shadow atlas and occlusion, the main pass, the display chain (glow, depth of field, PostColor, SMAA or FXAA), and
  lays the UI scenes over the shown scene. Its input is the frame source and S1's `LookFrame` (lights, keys, probes).

The player has a plan maker per builder (`FramePlanMaker`, `TtPlanMaker`) and picks one by the slice (`PlanKind`:
`shaders/` in the episode means the exe's passes). Both plan makers already read the same `RuntimeFrameSource`.

What is already one:

- below the builders: prismarine's runner, plan types and codec, the frame context and kept slots (folds 1–3b,
  2026-11-25), and the pulled path: since 2026-11-26 every pass that draws S1's meshes pulls from the cooked pools and
  arrays as S2's do (the S1 cook spec, "Open");
- the cooked forms: geometry pools (gzipped), texture arrays, pulled programs, for both seasons.

What is not: everything that plans a frame. The survey ([research/2026-11-24/merge](../../../research/2026-11-24/merge/survey.md))
lists the parts side by side; its verdicts still hold. Twelve parts are the same function in two forms, eight are a
season's own procedure, two are gaps by design.

## The goal

One `FrameBuilder` and one plan maker. The builder owns what both exes do one way: targets and slots, the camera
block, kept draws, mesh draws over pools and arrays, skinning, particles' draws, text, UI views, screen overlays,
cursor, render scale. A pass set adds an exe's own passes in its order with its constants: the effect passes
(Minecraft2.exe's groups) and the look passes (S1's shadows, forward main pass, display chain, outlines, render
textures, stage duplicates). Files are named by function; no `tt_`, `s1`, `s2` (owner, 2026-11-13).

## The steps

Each step lands on its own through the gate and checks:

- D1 byte-identical, unless the step says why it moves (a new reference only with the owner's approval);
- S2's plans byte-identical over a replay: `route_plan --digests` on the treasure room route and on Ep201's;
- S1's plan digests on D1's route (`tt_route_plan`, fold 1) where the step touches S1's planning;
- the allocation lint, and the release replay's allocation per frame where a hot path moves.

### M. Measure first

- **M1, the draw census.** `MCSM_DRAW_CENSUS` over D1 and the heavy scenes of both seasons (S1: the town fair,
  the temple hub, Ep105's fortress; S2: the treasure room, Beacon Town, Ep205's control center): draws per pass,
  kept and rebuilt, rows, skinned, by kind. The survey's missing half; it sets which parts carry the frame.
- **M2, the baseline.** Release replays of the same scenes: CPU build time, GPU time, allocation per frame. Every
  later step is measured against it.

### A. One plan maker

- **A1.** `FramePlanMaker` takes what `TtPlanMaker` does on top of the shared source: the S1 particle emitters
  stepped on each applied frame, and the look's `LookFrame` refresh. `TtPlanMaker` goes; `PlanKind` keeps only where
  a slice's programs live and whether the session paints the cursor. Plans unchanged (D1, digests).

### B. The shared parts, one at a time

In this order, small first, each its own landing. S1's form goes, S2's file becomes the function's, renamed if its
name is a season's.

- **B1, targets.** S1's inline `TargetSpec`s and `@w` sizes into `frame_targets.dart`'s allocation.
- **B2, the camera block.** `tt_camera.dart` into one camera block maker with each exe's layout as data (S1's
  `FrameInfo` carries a depth offset per draw; S2's camera buffer view does not).
- **B3, render scale.** S1's `@w` targets and `TtUpscaleFragment` through `upscale_pass.dart`.
- **B4, screen overlays.** `tt_screen_overlays.dart` into `ui_screen_overlays.dart`.
- **B5, the cursor.** S1's cursor drawn by `ui_cursor.dart` from the frame source's `GameCursor`, as GameApp.exe
  draws it (an engine overlay); the session stops painting it. Captures of the cursor over D1's route compare old
  and new.
- **B6, world text.** `tt_text_plan.dart` into `world_text.dart` and `ui_text.dart`; S1's fonts and placement as data.
- **B7, particles' draws.** `tt_particle_plan.dart` into `particle_draws.dart`; the simulations stay per season.
- **B8, kept draws.** `tt_kept.dart` into `mesh_draw_kept.dart`.
- **B9, mesh draws.** `tt_agent_draws.dart` (900 lines) into `mesh_draws.dart` and its `mesh_draw_*` parts over the
  pools and arrays: S1's draw keys, render layers and material blocks as the look's data, its sort as a season rule
  on `mesh_order.dart`'s sort. The largest step; it may take two landings (opaque, then blended and outlines).
- **B10, UI views.** `tt_views.dart` into `ui_passes.dart`: S1's UI scenes as views over the shown scene with the
  look's simple lighting (S2's views cluster their lights into the light grid).

### C. One builder

- **C1.** `FrameBuilder` takes a pass set. S2's group list becomes the effect passes. What is left of S1's builder
  becomes the look passes: `tt_shadow_plan` and `tt_shadow_keep` (the shadow atlas and occlusion), the forward main
  pass, `tt_post_plan` (glow with its MAX pass, depth of field, PostColor, SMAA or FXAA), `tt_outline_plan`,
  `tt_render_textures`, `tt_duplicates`. `TtFrameBuilder` goes; every file is named by its function.

### D. The plain path and one cooked layout

- **D1.** The plain mesh path goes: `tt_meshes.dart`'s packing, `tt_glb.dart`, the PNG and texture uploads of S1's
  meshes, the plain mesh programs, `MCSM_PULLED=off`. First the passes that still draw meshes plainly pull too: the
  glow mask's `MaskFragment.frag`, the `glow_over` pass and the UI scenes' main passes (the census, M1).
- **D2.** S1's cooked layout becomes S2's: scenes in `cooked/<scene>`, the pulled programs in `cooked/shaders`, the
  plain programs (particles, text, post, UI) in the episode's `shaders/`, so a debug build (Flutter's own engine,
  which cannot parse pulled bundles) still parses what it loads. The S1 episodes are cooked again.

### E. Skinning in one dispatch

- **E1.** S1's skinned draws skin in the frame's compute dispatch with an S1 skinning program of S1's arithmetic;
  the pulled skinned stages read its output; the per-draw `JointInfo` blocks go. First a census of non-uniform scale
  in S1's palettes (the rigs' binds, the chores' scale keys): positions and normals written per vertex keep S1's
  inverse transpose only without it; the skin matrix per vertex keeps it always at 48 bytes a vertex. D1 is taken
  again if float order moves it.

### F. Shared post programs

- **F1.** One PostColor program for both: S2's form with S1's premultiplied alpha and 8-bit store as features
  (`fma` may move a last bit in D1). The depth of field's prepare is one program; the blurs and composites stay
  two (two versions of the exe's). SMAA's edge pass is one program; weights and blend stay two (2.7 and later).

### G. Afterwards (not the merge itself)

- **G1, R1: materials as data.** S2's Mesh (thousands of translated programs per episode) as one program per
  lighting key with its materials as data, as S1's surfaces are; one lit-geometry path. The translated programs stay
  the picture's test oracle.
- **G2, generic parts to prismarine.** Kept draws, rows, the skinning batch and target allocation into prismarine's
  frame and render packages next to `prismarine_pbr` (plan step B5).

## Effort

Coordinator time, each step with its checks and landing: M about half a day; A half a day; B about three days
(B9 alone one); C a day; D a day with the S1 cook again; E a day; F half a day. The merge (A to F) is about a week and
a half of work. G1 is a project of its own.

## Open

- B9's sort. S1 sorts by render layer, view depth and set; S2's `mesh_order.dart` by its keys. The census (M1)
  shows whether one sort with season keys reproduces both orders exactly; S1's depth test (less-or-equal, last draw
  wins a tie) makes its order part of the picture.
- E1's world normal, as above.
- S1's `LookFrame` moves into the look passes' state or the frame source in A1, decided by what reads it.
- A debug build draws no pulled passes. After D, S1's meshes draw only pulled, so a debug build shows no S1 meshes;
  the integration tests check keys and timing, not the picture.
