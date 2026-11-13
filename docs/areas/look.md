# Look: S1's shading, shadows, post, particles and text

## What it is

The look draws the game's frame as S1's D3D9 renderer does, traced from the exe and checked against the oracle.
It runs on flutter_scene with custom materials and passes; frames must stay byte-identical across refactors and perf work.
The traced facts are in `docs/formats/telltale/visual/` ([shading](../formats/telltale/visual/shading.md), [shadows](../formats/telltale/visual/shadows.md), [materials](../formats/telltale/visual/materials.md), [post](../formats/telltale/visual/post.md), [particles](../formats/telltale/visual/particles.md), [text](../formats/telltale/visual/text.md)); this page says where they live in code and how to check them.

## Code

- `packages/mcsm_look` (pure Dart) — per-object constants, by folder:
  - `frame/`: `LookFrame`, `SceneLook` and the key readers, frames, GLB reading, skinned bounds;
  - `lighting/`: light agents and their keys, the 4-slot light selection with fade and hysteresis, SH folding, light groups, LightEnv probes (`ProbeSet`), specular;
  - `materials/`: material classification, `AgentLook` and its per-texture keys, `packLighting`/`materialParams`, surface maps, outline maths;
  - `shadows/`: shadow fits, cascades, screen tiles, projectors, the occlusion filter;
  - `post/`: glow, FX_PostColor and its keys, depth of field, anti-aliasing;
  - `text/`: Text2 layout (`layoutText`) and its keys.
- `packages/mcsm_look_scene` (Flutter), by folder:
  - `binding/`: `LookBinding` (with `look_attach`, `look_textures`, `look_variants`, `look_update`, `look_prewarm`, `look_layers`, `look_constants`, `look_debug`, `render_textures`) and `AgentBounds`;
  - `shadows/`: `TtShadows` (with `shadow_atlas`, `shadow_info`, `shadow_binding`, `shadow_render`, `shadow_occlusion`, `shadow_prepass`, `shadow_casters`, `shadow_instancing`, `retained_occlusion`) and Gobo Color;
  - `post/`: `TtGlow` and its mask, depth of field, FX_PostColor, SMAA, the display-space decode;
  - `draw/`: the TtMesh materials, outlines, `ParticleDraw`, `WorldTextDraw`, shared targets;
  - `instancing/`: the instanced TtMesh draws and their generated shaders' source;
  - the shaders: `tt_mesh*.fmat`, `tt_shadow_*.frag`, `tt_glow`, `tt_particle*`, `tt_text.fmat`.
- `packages/mcsm_particles` (pure Dart) — emitter parameters, the emitter update, bucket simulation and streak/sprite fill.
- `apps/mcsm_player/lib/src/binding/` — `scene_binding.dart` (agents to nodes, Location Info re-parenting, render scales, alternate meshes), `particles.dart`, `world_text.dart`, `camera.dart`, `overlay_view.dart`.
- `third_party/flutter_scene` — the vendored engine with our patches (`PATCHES.md`).

## How it works

- Look maths runs in the Telltale frame (F = diag(1,1,−1)); quaternions follow the exe's convention, not vector_math's `rotated`.
- The light composer is S1's own Lua in the game session, not a Dart copy.
- LightEnv attaches at the "head" joint; lightmapped sets get no LightEnv.
- The projection is the exe's: vertical FoV·π/240, 16:9 with bars in episodes; menus fill the window's shape.
- The game's RenderDelay holds presentation: a held frame is not drawn again; captures render every shot.
- Solid geometry is drawn twice, as in the exe: one G-buffer pass (depth, normal, glow mask, occlusion inputs), then the main passes; on GLES and Vulkan this follows the engine's feature bits.
- Shadows: every type-3 and type-9 light (up to 12) draws per-caster 1024² orthographic maps into a shared atlas (instanced across tiles); receivers read a screen-space occlusion buffer filtered by S1's FX_OcclusionFilter; casters write a slope bias.
- Glow (`--glow=on|off`) is S1's glow pass on unclamped HDR whenever FX Bloom Intensity > 0; toon outlines draw from converted hull primitives.
- Post: depth of field from the linear depth made right after the opaque prepass, FX Color and FX_PostColor (including the filmic tonemap of Tonemap Type 2 scenes), then SMAA 1x as the last 3D pass (`--aa=game|smaa|fxaa|off`).
- Skies and alpha modes 5 and 8 draw additive; per-camera clip planes come from the camera agents.
- Text2 draws in its own Text Render Layer; world text (WorldXYZ) is single-sided unless Text Double Sided; UI scenes draw with their own cameras over the 3D frame in exe order, using the game's fonts and textures.
- Particles: `module_particleemitter.prop` agents and `module_vfx_group.prop` groups (owned by their agent, hidden with it, bone emitters one frame behind as the exe) simulate on the frame dt; soft-depth emitters read the opaque linear depth; particles draw without fog.
- Chore texture values (kinds 0x10–0x1f) swap and hide texture instances and drive texture matrices.
- Render Quality comes from S1's own Project.lua; at level 1 only the DOF switches are applied ([decisions](../memory/decisions.md)).
- Metal compiles with fast math: an expression change in a shared shader body can change vertex bits, so instanced variants keep the body's arithmetic and read only their inputs from elsewhere.
- An edit to an `#include`d `.glsl` rebuilds the shader bundle; a shader error fails `flutter build` loudly.

## How to check it

- The D1 reference (`apps/mcsm_player/tool/d1_check.sh compare`) must stay byte-identical unless a change means to move it ([testing](testing.md)).
- For heavier changes, compare capture sets across scenes (treehouse, recap, TownFair, WildernessTile, EllieWitherstorm, MagnusCourtyard and the heavy scenes) frame for frame.
- Visual fixes are verified in real time with recorded frames (F6, `--record-frames`) and a side-by-side against the Wine oracle at the reported moment; oracle frames need the idle phases aligned first ([oracle](oracle.md)).
- GPU tests run as integration tests in the app (`flutter test integration_test/… -d macos`), since `flutter_tester` can't load flutter_scene's shader bundle; GPU work needs the display awake.
- `MCSM_DRAW_CENSUS` lists every draw of one frame in n; `MCSM_GPU_PASS_LOG` times passes.

## Open items

- Normal and environment maps, detail maps, the exe's own FXAA for level 1, and the level-1 frame itself are not drawn (warnings logged).
- A residual glow mismatch at about 0.05 % of D1 pixels; the occlusion pass skips outline hulls and non-TtMesh opaque materials that the exe's G-buffer draws.
- Particles: cross-bucket draw order, quad/rotation-3D geometry, sphere and cylinder spawn, affectors; point-sampled atlas mips.
- Text2: CJK breaks, image markup, Max Lines/Percent To Display paging.
- Measured residuals against the exe are listed as known differences, not chased.
- S2 draws through our own renderer (the renderer merge moves S1 onto it, [design](../superpowers/specs/2026-11-12-renderer-merge-design.md)): it is `mcsm_look/lib/src/render/` (the frame plan, its codec and JSON, the shader index and its reflection, constant blocks, the frame source; `builder/` the frame builder and its passes, `buffers/` the constant buffer fills, `materials/`, `lighting/`, `tables/` the exe's generated tables) and `mcsm_look_scene/lib/src/render/` (the runner, its stores and pulled passes); the player's `S2LookHost` runs it for S2's slices; its state, checks and open items are in [s2](s2.md) and the [S2d spec](../superpowers/specs/2026-11-03-s2d-look-design.md). S2's particles are `mcsm_particles`' `lib/src/s2/` emitter drawn by S2's frame plan ([s2/particles](../formats/s2/particles.md)); S1's particle code is untouched by it.
