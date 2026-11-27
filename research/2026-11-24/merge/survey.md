# The two frame builders

Track B, step 1, of the
[prismarine project plan](../../../docs/superpowers/specs/2026-11-24-prismarine-project-plan.md). The first pass compares the two builders by their files and pass sequences. The second pass reads the post
programs and the cursor side by side. The draw census of D1's frames and the heavy scenes of both seasons
(`MCSM_DRAW_CENSUS`) is still to take.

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
| Mesh data | `look_glb.dart` reads each GLB of the slice | `mesh_resources.dart` over the cooked pools | gap of S1: the cook (B2) |
| Textures | PNG per texture, `look_textures.dart` | texture arrays from the cook | gap of S1: the cook (B2) |
| Kept draws | `look_kept.dart`, 240 lines | `mesh_draw_kept.dart`, 541 lines | same function, two forms |
| Skinning | per draw in the vertex stage, a JointInfo block per agent | `mesh_skinning.dart`, one compute dispatch for the frame | same function, two forms |
| Draw order | Render Layer, view depth, set | `mesh_order.dart` | season procedure on a shared sort |
| Agent draws | `look_agent_draws.dart` | `mesh_draws.dart` with `mesh_draw_*.dart` | same function, two forms; S1's keys and constants stay S1's |
| Shadows | per-caster atlas, occlusion filter (`look_shadow_plan.dart`) | local-light maps, cascades, moment shadows | season procedure |
| Lighting | four-light forward, LightEnv probes | light grid, Enlighten | season procedure |
| Ambient occlusion | none | HBAO | gap of S1 by design: the exe has none |
| Glow | `look_post_plan.dart`, MAX pass for alpha sets | `post_passes.dart` glow | season procedure on shared targets |
| PostColor | `tt_post_color.frag` | `post_color.glsl` | same function, two forms: one program with S1's flags |
| Depth of field | `tt_dof_*.frag` | `dof_*.glsl`, in `post_color.glsl` | prepare: same function; blurs and composite: two versions of the exe's |
| Anti-aliasing | `tt_smaa_*.frag`, FXAA | `smaa_*.glsl`, `fxaa.glsl` | edges: same function; weights and blend: two SMAA versions |
| Outlines | `look_outline_plan.dart` | none | season procedure |
| Particles | `look_particle_plan.dart` | `particle_draws.dart`, `particle_state.dart` | same function, two forms; the simulations stay per season |
| World text | `look_text_plan.dart` | `world_text.dart`, `ui_text.dart` | same function, two forms |
| UI scenes | `look_views.dart` | `ui_passes.dart` | same function, two forms |
| Screen overlays | `look_screen_overlays.dart` | `ui_screen_overlays.dart` | same function, two forms |
| Cursor | painted by the player over the frame | `ui_cursor.dart` | same function, two forms: an engine overlay in both exes |
| Render textures | `look_render_textures.dart` | none | season procedure, S1 only |
| Stage duplicates | `look_duplicates.dart` | none | season procedure, S1 only (a quirk of the exe) |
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

## The post programs

S1's programs are hand-written for the renderer, `packages/mcsm_look_scene/shaders/tt_*`. S2's are in the effect form,
`packages/mcsm_convert/lib/effects/post/`.

**PostColor.** The stages and their arithmetic are the same: the per-channel rational tonemap (toe and shoulder split
at a cutoff, under a white point), the luminance with weights (0.3, 0.59, 0.11) after it, one curve for all channels
(filmic, intensity-scaled or linear), the vignette tint toward tint × luminance with ½|q|² raised to the falloff,
then the levels. S2's program also holds the depth of field's composite, the bokeh, the radial blur and a far curve
blended by depth (`POST_TONEMAP_DOF`), and it writes √luminance into alpha for the anti-aliasing. S1's divides out
and puts back premultiplied alpha and can round to the 8-bit store of the exe's target. One program serves both,
with S1's alpha and store as features. S2's form uses `fma` where S1's does not, which can move the last bit in D1.

**Depth of field.** Both exes ship Telltale's "new" depth of field. The prepare pass is the same function: the signed
circle of confusion from the near and far sharp and blurry planes, stored around a half. The blurs differ by
version. S1's take a weight table of up to five taps a side, near and far as separate draws. S2's compute a Gaussian
whose width follows the pixel's confusion, with near and far as two targets of one pass, and ours adds a reach map
that skips taps adding zero. The composites differ too: S1 blends two far levels (`FarV1x`, `FarV2x`) by `FarMax`
and steepens the confusion above 0.1; S2 has one far level scaled by min(FarMax, 0.05) × 20 and an optional bicubic.
S2's old three-level depth of field does not occur in S1.

**Anti-aliasing.** The edge detection is the same function: colour deltas against a threshold of 0.1 with local
contrast adaptation of a half, over the same neighbours. The blending weights and the final blend are two versions:
S1 transcribes SMAA 2.7 at the HIGH preset; S2's breaks ties the other way and takes the later sign convention.
They stay two programs, each with its exe's constants.

**Cursor.** Both exes draw the cursor as an engine overlay over the back buffer, not as a scene agent
([input](../../../docs/formats/telltale/engine-api/input.md) "Cursor" for S1, `ui_cursor.dart` for S2). The player
paints S1's from Flutter over the frame. The shared builder can draw both through `ui_cursor.dart` once S1's frame
source gives a `GameCursor`.

## The draw census

Taken 2026-11-26 with `route_plan.dart --draw-census` (`packages/mcsm_game/tool/src/draw_census.dart`): each pass's
draws by kind, at three times of a route.

| Frame | Passes | Draws | Meshes | Skinned (S2's streams) | Blended | Inline | Compute |
|---|---|---|---|---|---|---|---|
| S1, D1's treehouse, 10 / 33 / 53 s | 26 | 392 / 331 / 373 | 360 / 305 / 343 | 0 | 2 | 26–32 | 0 |
| S1, Ep101's town fair, 10 / 30 s | 31–34 | 1,115 / 1,337 | 1,057 / 1,281 | 0 | 24–27 | 56–58 | 0 |
| S2, the treasure room route, 10 / 30 / 60 s | 150–162 | 734 / 729 / 630 | 657 / 652 / 553 | 130–203 | 4–14 | 77 | 79–92 |

- S1's frame is its shadow atlas (25–401 caster draws), the occlusion prepass (127–401), the main pass (133–456) and
  the glow mask; S2's is the local lights' shadow maps (69–187 draws each), the G-buffer, the cascades and the main
  pass, with 79–92 compute dispatches (skinning, culls, HBAO, the light grid, Enlighten).
- S1 has no kept rows: every draw is planned each frame. S2's rows hold its opaque batches.
- S1's skinned draws skin in their vertex stage (no streams); S2's in the compute dispatch.
- Two S1 passes draw meshes outside the pulled passes: `glow_over` (the MAX pass of alpha sets, 13 draws at the town
  fair) and the UI scenes' main passes (`main ui_dialog.scene`, 9 meshes). They need pulled forms before the plain
  path goes.

## Still to take

- S1's UI scenes against `ui_passes.dart`: S2's views cluster their own lights into the light grid; S1's UI scenes
  take the look's simple path.
