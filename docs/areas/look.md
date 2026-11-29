# Look: S1's shading, shadows, post, particles and text

## What it is

The look draws the game's frame as S1's D3D9 renderer does, traced from the exe and checked against the oracle.
It runs on our own renderer (the frame plans S2 draws with, on Metal and Vulkan): S1's frame builder emits each frame's plan from the game's state and the slice, and the runner records it.
The traced facts are in `docs/formats/telltale/visual/` ([shading](../formats/telltale/visual/shading.md), [shadows](../formats/telltale/visual/shadows.md), [materials](../formats/telltale/visual/materials.md), [post](../formats/telltale/visual/post.md), [particles](../formats/telltale/visual/particles.md), [text](../formats/telltale/visual/text.md)); this page says where they live in code and how to check them.

## Code

- `packages/mcsm_look` (pure Dart) — S1's maths, by folder:
  - `frame/`: `LookFrame`, `SceneLook` and the key readers, frames, GLB reading, skinned bounds;
  - `lighting/`: light agents and their keys, the 4-slot light selection with fade and hysteresis, SH folding, light groups, LightEnv probes (`ProbeSet`), specular;
  - `materials/`: material classification, `AgentLook` and its per-texture keys, `packLighting`/`materialParams`, surface maps, outline maths;
  - `shadows/`: shadow fits, cascades, screen tiles, projectors, the occlusion filter;
  - `post/`: glow, FX_PostColor and its keys, depth of field, anti-aliasing;
  - `text/`: Text2 layout (`layoutText`) and its keys;
  - `render/builder/`: the one `FrameBuilder` (`frame_builder.dart`) over a season's pass set, its kept parts (kept draws, rows, the skinning batch's books, the frame slots) from `prismarine_frame`: S2's `EffectPasses` (`effect_passes.dart` and the `mesh_*`, `post_*`, `shadow_*` files), S1's `LookPasses` (`look_*.dart`): agents' draws (`look_agent_draws`, their sets kept while what they read holds, `look_agent_sets`, through the reads check both seasons share, `agent_reads.dart`), shadows (`look_shadow_plan`), post (`look_post_plan`), particles, outlines, texts, the UI and other scenes as layers (`look_views`), the draws kept from frame to frame (`look_kept`), the skinned draws skinned once a frame (`skin_once.dart`). At a render scale under 100 % ("Render - Scale", [design](../superpowers/specs/2026-11-19-render-scale-design.md)) the 3D scenes up to the first UI scene are built at the work size on targets tagged `@w`, scaled up into the back buffer by our upscale program (`upscale_pass.dart`, rows, then columns; S2's frames scale through it too), and the UI scenes draw over it at the view's size; a debug build, without our programs, draws at the view's size.
- `packages/mcsm_look_scene/shaders/` — our own program set, `frame/Frame/` (the screen quad for overlays and cursors, the sprite program for both seasons' texts and S1's particles, the upscale program for a render scale), cooked by the player's shader entry `frame` and shipped in the app (`FramePrograms`); and S1's programs as the cook compiles them: `tt_mesh/` (the mesh and outline programs in the old look's material form, and its text and particle programs, no longer drawn and cooked until the plain path goes, over the engine GLSL of `shaders/scene/`; the skinned stages over `tt_skinned_body.glsl`, which reads the joints from a JointInfo block) and the post and shadow passes (`tt_glow*`, `tt_dof*`, `tt_post_color`, `tt_smaa*`, `tt_shadow_*`), listed by the `tt_*.shaderbundle.json` manifests; its `lib/src/render/` holds the slice's side of the runner both seasons share (`Assets`, which implements `RenderAssets`, `look_meshes.dart` and the pulled layout `slicePulledLayout`); the runner is prismarine's `prismarine_render` (its `docs/areas/render.md`).
- `prismarine_frame` (prismarine, its `docs/areas/frame.md`) — the frame plan both seasons' builders make, the plan codec between the build isolate and the UI, the plan's JSON form (mcsm's stored plans carry the tag `planFormat`, `mcsm.s2frame/1`), the GPU scene's rows and the cook's data model.
- `packages/mcsm_particles` (pure Dart) — `gameapp.dart`: GameApp.exe's emitter parameters, emitter update, bucket simulation and streak/sprite fill (`minecraft2.dart` is S2's, [s2](s2.md)); `mcsm_game`'s `RuntimeParticles` steps S1's emitters on the game's frames.
- `tools/mcsm` `cook --programs` — S1's programs into a slice's `shaders/` and their pulled forms into `cooked/shaders` (Metal and Vulkan), as S2's episodes hold theirs.
- `apps/mcsm_player/lib/src/app/session/look_plan_maker.dart` — S1's plans in the player (on the build isolate), behind the look host S2 shares.

## How it works

- Look maths runs in the Telltale frame (F = diag(1,1,−1)); quaternions follow the exe's convention, not vector_math's `rotated`.
- The light composer is S1's own Lua in the game session, not a Dart copy.
- LightEnv samples at the agent's `Render LightEnv Node` joint ("head" by default); lightmapped sets get no LightEnv.
- The projection is the exe's: vertical FoV·π/240, 16:9 with bars in episodes; menus fill the window's shape.
- The game's RenderDelay holds presentation: a held frame shows the last drawn; a capture builds the second before each shot.
- The occlusion pass is the frame's opaque depth prepass: its second output is the depth of field's linear depth, and the glow mask draws only the glowing sets over its depth.
- Shadows: every type-3 and type-9 light (up to 12) draws per-caster 1024² orthographic maps into a shared atlas; receivers read a screen-space occlusion buffer filtered by S1's FX_OcclusionFilter; casters write a slope bias. Agents out of the view draw nothing but still cast.
- Glow is S1's glow pass on unclamped HDR whenever FX Bloom Intensity > 0; toon outlines draw from converted hull primitives.
  The mask's alpha-path sets take SceneGlow's MAX, which the GPU API lacks, in their own pass (`glow_over`): each fragment in front of the opaque linear depth writes its g at depth 1 − g, and GlowPrepare takes the larger of that and the opaque mask; a slice cooked before those programs screen-blends them (`g + m − g·m`).
- Post: depth of field, FX Color and FX_PostColor (including the filmic tonemap of Tonemap Type 2 scenes), then SMAA 1x (or FXAA where the prefs pick it) as the last 3D pass.
- Skies and alpha modes 5 and 8 draw additive; per-camera clip planes come from the camera agents.
- A camera's `Exclude Agents` leaves each agent it names out of that camera's view (main pass, glow, occlusion and outlines); the agent still casts, and what hangs from it still draws ([materials](../formats/telltale/visual/materials.md) "Exclude Agents"): Next Time On's lineup, the temple hub's Reuben, the cottage's wall.
- Render to texture: a texture instance with a `Render Camera` samples that camera's picture, drawn before its scene's own view as a main view of the scene (its lights, shadows and the camera's Exclude Agents, the main passes alone, the shown camera's exposure and FX Color) into a target Render Size wide, `@rtt<w>x<h>` targets of its own and the shared shadow atlas (`look_render_textures.dart`, [materials](../formats/telltale/visual/materials.md) "Render to texture and camera Exclude Agents"); a view is drawn while a shown draw samples it (the exe draws every one every frame: the same picture), and a Render Camera a chore clears leaves it the camera it had. Next Time On's panes, the temple hub's night cross-fades and the End mansion's split screen use it.
- Stage duplicates (`look_duplicates.dart`): of two rigid agents in one place showing the same blocks through other meshes, the later in the scene's agent list draws eight 24-bit depth steps further back (its FrameInfo's depth row moved), so the earlier one's exactly coplanar faces win as in the exe ([shadows](../formats/telltale/visual/shadows.md) "Equal-depth surfaces"; Ep104's launch with both shown draws the Blocks agent's picture alone, `$MCSM_DATA/evidence/s1sweep/sbs/ep104_dup2_detail.png`).
- Render 3D Alpha's depth pre-draw: a set on the alpha path of an agent with Render 3D Alpha draws once more ahead of its colour sets, depth only ([materials](../formats/telltale/visual/materials.md) "Render 3D Alpha's depth pre-draw").
- A pass's rows reach the UI isolate's runner in the builder's order (prismarine's plan codec sends the order whenever the row ids change), and S1's pulled passes keep that order ([one-builder spec](../superpowers/specs/2026-11-24-one-builder.md)): a UI scene's fill at Render Layer 9999 covers the pause menu's buttons and texts while it fades. The key art's dome draws in its place every frame ([materials](../formats/telltale/visual/materials.md) "Render Layer").
- Text2 draws in its own Text Render Layer; world text (WorldXYZ) is single-sided unless Text Double Sided. Each UI scene and other drawn 3D scene is a layer over the shown one, with its own camera, look and depth, in the exe's order.
- Particles: `module_particleemitter.prop` agents and `module_vfx_group.prop` groups (owned by their agent, hidden with it, bone emitters one frame behind as the exe) step on each game frame's dt; each draws in its own scene's frame; particles draw without fog.
- Chore texture values (kinds 0x10–0x1f) swap and hide texture instances and drive texture matrices; each texture samples with its own address modes.
- Render Quality comes from S1's own Project.lua; at level 1 only the DOF switches are applied ([decisions](../memory/decisions.md)).

## How to check it

- The D1 reference (`dart apps/mcsm_player/tool/d1_check.dart compare`) must stay byte-identical unless a change means to move it ([testing](testing.md)).
- For heavier changes, capture the corpus routes' frames and compare them frame for frame against the last good build's.
- Visual fixes are verified in real time with recorded frames (F6, `--record-frames`) and a side-by-side against the Wine oracle at the reported moment; oracle frames need the idle phases aligned first ([oracle](oracle.md)).
- `mcsm_game`'s `tool/route_plan.dart` writes one frame's plan headless; the player replays it (`--plan-replay`) and dumps every target. `MCSM_GPU_PASS_LOG` times passes. `--build-from=<t> [--codec]` builds a stretch of frames as the player's build isolate does and prints their CPU time (with `--out`, the last one's plan; with `--forget` it lets go of a closed scene's agents as the player's plan maker does, so `--build-from=0` builds the player's state from a route's start, kept draws and skinning places included); `--scene=<set>:<script> --command=<the button's Lua>` enters a debug start, and `--lua=<t>:<code>` reaches a moment no route leads to (a chore started on its own, as the oracle's `lua` does on the exe's side); `--cursor` draws the game's cursor at cursor 0, which `--lua=<t>:CursorSetPos(Vector(x, y, 0))` moves.

## Open items

- Normal and environment maps, the exe's own FXAA for level 1, and the level-1 frame itself are not drawn (warnings logged).
- The End mansion's split screen (`cs_gatOuttaHere_1`, 7.10–7.77 s) tints the frame blue where GameApp.exe's darkens it: the port's RenderTexture holds cam_renderToFlat's view (black with a blue water plane) under the quad's 0.8 alpha, while the exe's frame keeps the main view's colours (`$MCSM_DATA/evidence/look4/sbs/ep103_mansion_split_exe_branch_rtt.png`); what the exe's texture holds then is not settled (put before the shown camera at full alpha before the chore, it draws black with and without its Render Camera, `look4/oracle/mansion_rtt3.txt`).
  The quad's place is the exe's: its local and world positions equal GameApp.exe's to 1e-4 at every frame of 7.0–7.47 s (`$MCSM_DATA/evidence/look4/oracle/mansion.log`, `$MCSM_DATA/evidence/look4/mansion_port_probe.txt`); it rises 0.6 m in the 31 ms after 7.205 s, so frames a frame apart differ by half a screen.
  A headless plan of this moment needs the frames before the chore built (`route_plan --build-from`): the chore clears the Render Camera from its first frame, and a builder that never saw the camera draws only the clear colour.
- S1's cursor against GameApp.exe (`$MCSM_DATA/evidence/exechk`; the treehouse's first choice, the exe's
  `oracle/cursor.txt` and the port's `route_plan --cursor` plans at 1024 × 576, replayed): at four places of a moving
  mouse and over the first choice button the port's cross covers the exe's pixels exactly, 28 of a 32-pixel quad
  centred on the mouse, white with cursor_default and pale yellow with cursor_highlight from the first frame of the
  hover (`sbs/cursor_move1.png`, `cursor_hover.png`). Open: with bars the exe's cursor 0 is a fraction of the whole
  window, the port's of the 16:9 render area ([input](../formats/telltale/engine-api/input.md) "Cursor"), so a
  script's `CursorSetPos` and `CursorGetPos` values differ there, as S2's do ([s2](s2.md)). Not looked into: the
  headless plans of that choice at 22–24 s draw its buttons higher than the exe's 4:3 window does and without their
  labels, which the plan lists (`port/cur7.png`).
- Render-texture views against GameApp.exe after the exe camera maths: Ep101 Temple Hub Night's cross-fade at
  `cs_buildShelter_6` 19.75 s, where the frame is cam_crossFadeB's render texture alone, matches the exe's frame but
  for a shift of about a pixel up and left of the whole picture, the overlays in place (mean difference 4.3 levels
  unshifted, 3.1 shifted; `$MCSM_DATA/evidence/exechk/sbs/hub6_1975.png`, the exe's `rtt1/oracle/hub6`). Recorded,
  not chased; the End mansion's split screen shows no camera picture in the exe (above).
- Stage duplicates after the exe camera maths: Ep104's launcher at `cs_launch_4` 11.33 s with both agents shown is
  byte-identical to the Blocks agent alone in the port (`$MCSM_DATA/evidence/exechk/sbs/dup2_both_vs_blocks.png`), as
  the exe's launcher changes nothing on screen, and differs from the capture before the change in 4,791 of 921,600
  pixels, the Blocks' own edge-on side faces, whose stripes change from frame to frame in the exe too
  (`dup2_1133_zoom.png`, `dup2_1133_zoom_preB2.png`).
- S1's loading screen: S1 sessions bind `OverlayShow` and `OverlayShowLoadingScreen` as S2's do, so `_system.lua`'s show at each Lua state's start and the scene open's hide run the loading screen's fade ([s2/overlays](../formats/s2/overlays.md) "S1").
  GameApp.exe's render thread steps that fade on the wall clock, also through the load, so after Ep107 Lab Interior's debug start it shows full black and the spinner beside the save indicator (`$MCSM_DATA/evidence/s1fix/sbs/e107_lab_saveicon_fix.png`); the port steps it at the frame's time with no load time, so at 1/30 s the black reaches 0.27 and is gone 0.4 s after the start (`$MCSM_DATA/evidence/s1open/d1/`), S2's wall-clock difference.
  Live S1 slices cut before the walk took `project_overlay.prop`'s overlays draw neither until their targeted refresh ([pipeline](pipeline.md)).
- Ep101–Ep105's checkpoint sheets at the exe's fixed 1/30 s (`$MCSM_DATA/evidence/s1fix/sbs/`, `metrics15.txt`): Ep102 Ellie Interior, Nether Transition (`cs_arrival_1`), the End (`cs_theEnd_24`), Jungle Fortress Night and the throne room match; five checkpoints were lit otherwise (`flag_a.png`, `flag_b.png`), traced against GameApp.exe's light agents and an apitrace of each frame (`$MCSM_DATA/evidence/s1open/light/`):
  - Town Fair Hall `cs_kickedOut_1` 14.8 s: every light agent and the rig equal the exe's within 1 cm, Owen's draws get the exe's light slots, positions, colours and wraps (a plan built from the route's start), and his face matches the exe's (mean (145, 113, 108) on both); Lydia's diffuse constant is the exe's 0.72 (her texture instance's Light Intensity × Light Intensity Diffuse, [materials](../formats/telltale/visual/materials.md) "Texture instance draw keys"); the exe's c60 (2.033, −1.033, 0.871, 1) is no input of the characters' per-pixel-lit program (its disassembly reads c0–c5, c16–c17, c20, c25–c27, c36, c54, c56, c57, c63, c64, c66) but a register another program left (`$MCSM_DATA/evidence/s1open2/hall/`).
    The back wall and its lit patch were brighter in the port because the glow mask screen-blended the spotlight cone's front and back faces (0.51 where the exe's MAX keeps 0.3); with the MAX pass they match (wall (27, 24, 45) against (27, 23, 44), patch (106, 97, 121) against (106, 96, 120); `$MCSM_DATA/evidence/s1open3/sbs/e101_hall_wall.png`).
    The wall's lightmapped draws themselves equal the exe's: constants, lightmap and diffuse texels, and the lightmap UV (`$MCSM_DATA/evidence/s1open3/hall/`).
  - Farlands Swamp `cs_Enter_2` 7.0 s and Forest Cave `cs_Enter_1` 14.8 s (the port darker) and Nether Transition `cs_arrival_31` 1.7 s (the lava tunnel's lights 64.8 m apart): the torch flickers and the tunnel's tile loop are WalkAnimator idles with random phases; with the exe's idle times set into the port every light equals the exe's ([Q-ep104-flash-idle-phase](../quirks/Q-ep104-flash-idle-phase.md)).
  - Magnus Courtyard `cs_enterAxel_3` 14.8 s: every light agent equals the exe's; not traced further.
  - Ep104 Forest Chasm's beam glow (`amb_transitionStageTwo_1` 2.07 s): the same screen blend over the five beam cones (`obj_coneWitherstormA01`–`07`); with the MAX pass the frame's mean is 84.0 against the exe's 88.5 (main 103.8) and the pink hot spot at the beam's top is gone (`$MCSM_DATA/evidence/s1open3/sbs/e104_chasm_beam.png`); the ground under the beam stays a few levels darker and softer than the exe's.
- Soft particles and Gobo Color have no S1 data to draw; toon outlines and the bridge's projectors are not yet seen on screen.
- Particles: cross-bucket draw order, quad/rotation-3D geometry, sphere and cylinder spawn, affectors; point-sampled atlas mips.
- Text2: CJK breaks, image markup, Max Lines/Percent To Display paging.
- Real time: the slowest frames run about 13 ms against the old look's 8.4 (the UI isolate held ~3 ms a frame outside its timed work; [the merge's design](../superpowers/specs/2026-11-12-renderer-merge-design.md)).
- The owner's Ep101 notes of 2026-11-29 (`$MCSM_DATA/runs/20261129-192914`, side-by-sides in `$MCSM_DATA/evidence/s1ui/`): the tutorial notification's icon and the choice timer's masks drew in every replay of that route, also on the build before the codec fix. The fix is not seen on those two named frames. Their cause is taken to be the codec's row order (at 202.65 s the rows the UI isolate got were in another order than the builder's, `route_plan --replica --codec --build-from=0`). The exe's timer frame is of the treehouse's first choice at another time of its timer.
- S2 episodes cooked with `cooked/runtime` (104 of Ep201's meshes) draw those meshes pulled instead of from their records: not cooked or looked at yet.
- S2's renderer and its open items are in [s2](s2.md) and the [S2d spec](../superpowers/specs/2026-11-03-s2d-look-design.md).
