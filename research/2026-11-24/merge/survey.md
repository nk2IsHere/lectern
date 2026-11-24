# The two frame builders, first pass

Track B, step 1, of the
[prismarine project plan](../../../docs/superpowers/specs/2026-11-24-prismarine-project-plan.md). This first pass compares the two builders by their files and pass sequences. The second pass adds D1's frames and the
heavy scenes of both seasons with `MCSM_DRAW_CENSUS`, and it settles each verdict below.

Both builders are in `packages/mcsm_look/lib/src/render/builder/`. S1's is `TtFrameBuilder` with its parts `tt_*.dart`,
5,082 lines in 15 files. S2's is `FrameBuilder` with 52 files of 16,008 lines. S1's builder imports nothing from S2's
files. It shares only `FrameSource`, `RenderPrefs` and `texture_file.dart`, and the plan types, codec and runner of
prismarine below them.

## Pass sequences

S1, per scene (`TtFrameBuilder._scenePasses`): the scene's render textures as views of their own, the shadow passes
(per-caster maps in a shared atlas, then the occlusion prepass and its filter), the main pass into `hdr` with opaque
draws, translucent draws back to front and particles, then the display passes (glow mask, glow over, glow, depth of
field, PostColor, SMAA or FXAA). UI scenes are layers over the shown scene, each with its camera and look.

S2, per frame (`FrameBuilder`): mesh draws collected once, skinning in a compute dispatch, local-light shadows, the
Enlighten dusters, the G-buffer, linear depth and depth range, HBAO, the key light's cascades, the light grid, the
main pass, then post (glow, depth of field, PostColor, SMAA, FinalResolve) and the UI views.

## The parts side by side

| Function | S1 | S2 | First verdict |
|---|---|---|---|
| Mesh data | `tt_glb.dart` reads each GLB of the slice | `mesh_resources.dart` over the cooked pools | gap of S1: the cook (B2) |
| Textures | PNG per texture, `tt_textures.dart` | texture arrays from the cook | gap of S1: the cook (B2) |
| Kept draws | `tt_kept.dart`, 240 lines | `mesh_draw_kept.dart`, 541 lines | same function, two forms |
| Skinning | per draw in the vertex stage, a JointInfo block per agent | `mesh_skinning.dart`, one compute dispatch for the frame | same function, two forms |
| Draw order | Render Layer, view depth, set | `mesh_order.dart` | season procedure on a shared sort |
| Agent draws | `tt_agent_draws.dart` | `mesh_draws.dart` with `mesh_draw_*.dart` | same function, two forms; S1's keys and constants stay S1's |
| Shadows | per-caster atlas, occlusion filter (`tt_shadow_plan.dart`) | local-light maps, cascades, moment shadows | season procedure |
| Lighting | four-light forward, LightEnv probes | light grid, Enlighten | season procedure |
| Ambient occlusion | none | HBAO | gap of S1 by design: the exe has none |
| Glow | `tt_post_plan.dart`, MAX pass for alpha sets | `post_passes.dart` glow | season procedure on shared targets |
| Depth of field, PostColor, anti-aliasing | `tt_post_plan.dart` | `post_passes.dart` | likely same function, two forms; the survey's second pass compares the programs |
| Outlines | `tt_outline_plan.dart` | none | season procedure |
| Particles | `tt_particle_plan.dart` | `particle_draws.dart`, `particle_state.dart` | same function, two forms; the simulations stay per season |
| World text | `tt_text_plan.dart` | `world_text.dart`, `ui_text.dart` | same function, two forms |
| UI scenes | `tt_views.dart` | `ui_passes.dart` | same function, two forms |
| Screen overlays | `tt_screen_overlays.dart` | `ui_screen_overlays.dart` | same function, two forms |
| Cursor | through the UI scene | `ui_cursor.dart` | to check |
| Render textures | `tt_render_textures.dart` | none | season procedure, S1 only |
| Stage duplicates | `tt_duplicates.dart` | none | season procedure, S1 only (a quirk of the exe) |
| Camera | `tt_camera.dart` | `CameraBufferView` | same function, two forms |
| Render scale | `@w` targets and `S1/TtUpscaleFragment` | `upscale_pass.dart` | same function, two forms |
| Targets | inline `TargetSpec`s | `frame_targets.dart`, `frame_slots.dart` | same function, two forms |

## What follows from it

- The shared builder takes the rows marked "same function, two forms": kept draws, skinning, agent draws over pools
  and arrays, particles' draws, text, UI, overlays, camera, render scale and targets. S1 then keeps its constants and
  keys, its shadows, lighting, glow, outlines, render textures and duplicates as passes of the shared builder.
- S1's cook (B2) comes first. Mesh data and textures through pools and arrays are what the shared agent draws read.
- S1's skinning moves to the compute dispatch. Its per-draw JointInfo blocks go, which is where float order can move
  bits in D1. The plan's rule applies: D1 is taken again once, stated in the landing.
- R1 (materials as data) fits the shared agent draws: S1's few surfaces are the first users, S2's Mesh follows.

## Second pass, to do

- The draw census of D1 and the heavy scenes of both seasons, as M0 of the 2026-11-12 merge took it.
- The programs of the post chains, side by side, to settle whether depth of field, PostColor and SMAA are one program
  with two parameter sets.
- The cursor and the UI scenes of S1 against `ui_passes.dart`.
