# Look: S1's shading, shadows, post, particles and text

## What it is

The look draws S1's frame as GameApp.exe's D3D9 renderer does, traced from the exe and checked against the oracle.
It runs on the one renderer of both seasons ([decisions](../memory/decisions.md) "Engine and rendering"): S1's pass set
emits each frame's plan from the game's state and the slice and prismarine's runner records it on Metal or Vulkan.
The traced facts are in `docs/formats/telltale/visual/` ([shading](../formats/telltale/visual/shading.md),
[shadows](../formats/telltale/visual/shadows.md), [materials](../formats/telltale/visual/materials.md),
[post](../formats/telltale/visual/post.md), [particles](../formats/telltale/visual/particles.md),
[text](../formats/telltale/visual/text.md)); this page says where they are in code and how to check them.
S2's look is in [s2](s2.md).

## Code

- `packages/mcsm_look` (pure Dart) — S1's maths, by folder:
  - `frame/`: `LookFrame`, `SceneLook` and the key readers, frames, GLB reading, skinned bounds;
  - `lighting/`: light agents and their keys, the 4-slot light selection with fade and hysteresis, SH folding, light
    groups, LightEnv probes (`ProbeSet`), specular;
  - `materials/`: material classification, `AgentLook` and its per-texture keys, `packLighting`/`materialParams`,
    surface maps, outline maths;
  - `shadows/`: shadow fits, cascades, screen tiles, the occlusion pass's cells, projectors, gobos, the occlusion
    filter;
  - `post/`: glow, FX_PostColor and its keys, depth of field, anti-aliasing, the extended range;
  - `text/`: Text2 layout (`layoutText`) and its keys;
  - `render/builder/effect_programs.dart` and `render/tables/effect_table.g.dart`: the app's effects with their
    features, made by `tool/effect_table.dart` from the effects folder; `EffectForms.program` gives a draw's program
    by its static values and specialized values, made once per combination, and `flag` a bit of the flag word;
  - `render/builder/`: the one `FrameBuilder` (`frame_builder.dart`) over a season's pass set, with its kept parts
    (kept draws, rows, the skinning batch's books, the frame slots) from `prismarine_frame`. S2's pass set is
    `EffectPasses` (`effect_passes*.dart` and the `mesh_*`, `post_*`, `shadow_*` files). S1's is `LookPasses`
    (`look_*.dart`): the agents' draws (`look_agent_draws`; their sets, `look_agent_sets`, kept while what they read
    holds, through the reads check both seasons share, `agent_reads.dart`; their kept draws, `look_agent_keep`, and
    record by number, `look_agent_memo`), shadows (`look_shadow_plan`, `look_shadow_keep`), post (`look_post_plan`),
    particles, outlines, texts, render textures, stage duplicates, the UI and other scenes as layers (`look_views`),
    the draws kept from frame to frame (`look_kept`) and the skinned draws skinned once a frame (`skin_once.dart`).
    `frame/look_reads.dart` keeps an agent's look and the scene's look while the keys they read read the same.
  - `render/materials/`: S2's compiled materials and their buffers (`t3_material.dart`), the program choice by pass
    CRC (`program_choice.dart`), the glTF material reader of both seasons (`look_material.dart`,
    `readLookMaterial`), whose `LookMaterial` `SliceAssets` gives each mesh batch beside its compiled record and
    property chain (`SliceMaterial`) and the reader of an S2 mesh's stored streams (`mesh_streams.dart`), the
    glTF attributes `_STORED_<SEMANTIC>_<set>` of the mesh `<mesh> streams`.
- `packages/mcsm_look_scene` — the programs and the slice's side of the runner both seasons share:
  - `render/assets.dart`: the runner's assets, which read every texture of either season as stored from its KTX2 file
    when a draw first asks for it, a font page as the slice texture `<font>_page<n>`. A converted texture is its KTX2
    file alone ([design](../superpowers/specs/2026-12-08-ktx2-only-design.md)): the look's checks for a texture
    (`look_textures.dart`, `look_shadow_keep.dart`), S1's SMAA lookups (`ktx2Rgba8`) and the particles' sprites read it
    too, and `ktx2LevelRgba8` (`render/texture_texels.dart`) decodes every format the slicer writes to RGBA8;
  - `shaders/frame/Frame/`: our own program set (the screen quad for overlays and cursors, the sprite program for both
    seasons' texts and S1's particles, the upscale program for a render scale, the grading, SMAA's edges, the skinning
    compute stage), cooked by the player's shader entry `frame` and shipped in the app (`FramePrograms`);
  - `shaders/effects/`: the effects of both seasons with their features in three tiers
    ([design](../superpowers/specs/2026-12-03-one-shader-set-design.md) "The effect framework"), cooked by the
    player's shader entry `effects` into the app's `effects_generated/` and loaded with `FramePrograms`, whose
    records carry a bundled build: prismarine's runner makes a draw ready ahead of its frame (`FrameRunner.prepare`,
    the warm-ups of a coming scene) only when both its stages have one. A pixel stage
    with the line `// vertex <id>` is an effect, by its path without the extension, such as `post/glow`.
    `bodies/effect.glsl` defines `FEATURE(X)`, which reads a static or a specialized feature, and `FLAG(word, X)`. A
    static feature is a line `// static NAME`, a specialized one a constant
    `layout(constant_id = n) const float NAME = 0.0;` and a flag a line `// flag NAME` (prismarine's
    `docs/areas/shaders.md` "Program forms"). The entry's `constants: defines` compiles the specialized features as
    defines for an engine before prismarine5. The effects so far are S2's post chain, particles, kernels and shadow
    maps: `post/`
    (glow, Gaussian blur with VERTICAL, motion and radial blur, the depth of field's half-size copy, reach map and
    blurs, SMAA's weights and final pass, FinalResolve with EXTENDED_RANGE, the linear depth, the depth reduction's
    first steps and the shadow atlas's mips), `hbao/` (the split of depth and normals and the join with DEINTERLEAVE,
    the occlusion with QUALITY and the blur with VERTICAL and WIDTH), `particle/` (Particle, one program for the exe's
    1,280, with ten of its features specialized and VAR_OUTPUT_DEPTH, which changes neither stage, left out),
    `compute/` (the depth reduction, the cascade fit, the casters' cull, the lights' depth parameters and clustering,
    the shadows' moment blurs `evsm_moments`, `evsm_rows` and `evsm_columns` with RADIUS, SDSM, INPUT_2X, ARRAY and
    RESOLUTION, which `EvsmKernels` gives by form, Enlighten's dusters with SPOT and the batched skinning, their
    features static) and `depth/` (the shadow maps' vertex stage with SKINNED static and CASCADE and CLIP_PLANES
    specialized with a cascade's depth clamp per pixel, the G-buffer with SKINNED, OUTPUT_DEPTH and ALPHA static and
    pre-Z with SKINNED and ALPHA static).
    Every S2 mesh draw takes an effect of the app or a library form of the episode's cook: the builder chooses the
    draw's program key among the slice's keys (`shaders/keys.json`, [slice](../formats/port/slice.md) "shaders/") as the
    exe chooses its program. The effect follows from the key and the material's description. A draw that no effect takes
    draws nothing and logs `no effect draws pass <type>` with the test that it fails (`mesh_draw_refusal.dart`), the
    missing library index of a cooked cache without its bundles first, which refuses every library draw. A standard
    material whose texture fields sample no texture of their own, such as a mouth whose base input is empty, draws
    although an agent moves its UV transform. `shadowEffect` (`shadow_effect.dart`) gives a shadow map's draw, a local light's
    map, a cascade's culled caster or a cascade's row, `depth/shadow` for a key with only those features and a material
    without a vertex function. `gBufferEffect` (`gbuffer_effect.dart`) gives a G-buffer draw `depth/gbuffer`, the plain
    form for a material whose depth passes read none of its values (`depthPlain`: a standard material without an alpha
    test, a custom surface that does not discard, a material without a surface of its own in the opaque blend class), the
    form with ALPHA for a standard material that does not move its vertices and tests its base texture's alpha at the
    first UV set against its cutoff (`gBufferAlphaMaterial`). Such a draw binds the standard block under
    BufferMaterialBase, made from the description and its values function over the agent's values with the material's
    buffers (`drawStandard`) and bound by role while they animate. It binds the base texture by role as
    Sampler_sMaterialInput0, the engine's black where the input holds no texture (`LookMaterial.emptyBase`). A base
    transform that agents move is the exe's transform of its parts (`movedTransform`), each the agent's value under its
    runtime name or the material's own, from the texture field's `MovedTransform`. `preZEffect` (`prez_effect.dart`)
    gives a pre-Z draw, a cinematic shadow's or a depth pre-draw of `Render 3D Alpha`, `depth/prez` in the same way, the
    plain form without a pixel stage. `linearDepthEffect` (`linear_depth_effect.dart`) gives the alpha meshes' linear
    depth draw (pass type 7, the window panes of Ep204's Admin Cabin and the menu's beacon) to `depth/linear_depth` for a
    standard material that samples its base texture at the first UV set, with SKINNED static and the base texture by
    role. A material with a vertex function draws its depth passes by a library form of `depth/shadow`, `depth/gbuffer`
    or `depth/prez` that the episode's cook writes (`DepthLibrary/`, `writeDepthLibraryPrograms`), whose position is the
    vertex function's (`bodies/depth_library.glsl`, `depthLibraryDraw` of `library_effect.dart`) and a custom surface
    that discards draws its G-buffer and pre-Z by such a form that runs the surface over its texture inputs, whose
    discard is the pass's alpha test (`bodies/depth_surface_vertex.glsl`, `depth_surface_pixel.glsl`). A texture field's
    input is the one whose texture an agent's property overrides under the field's runtime name, else the input of the
    lowest index whose own texture is the field's (`_fieldInput`), so an agent's texture in place of the material's own,
    such as a character's outfit or a mouth, binds by the input. The runner's own programs, the empty pixel stage of a
    depth-only draw and the stencil copies, are the app's `Frame/null.frag` and `Frame/stencil_copy.*`. `mesh/mesh_clustered` is
    the main pass of a standard material (the design's "The clustered mesh effect"): the slicer's Mesh effect over the
    standard block (`bodies/standard_surface.glsl`, `bodies/mesh_light.glsl`), with SKINNED, PULLED, GLOW, the
    mesh's streams TANGENT (for a normal map), UV1, LIGHTMAP and ENLIGHTEN and the maps' inputs MAPS static and the
    light model, SHADING and the material's maps and environment specialized.
    `clusteredEffect` (`clustered_effect.dart`) gives it for a key with compute skinning, the lightmap, HBAO, the light
    model and the line depth alone, to a material that `clusteredMaterial` takes: a standard surface without a vertex
    function whose texture fields' coordinates are in two slots. Its empty texture inputs are standard fields, which
    read the black of an empty input. The draw binds the material's inputs that hold the description's textures
    by role as `Sampler_sMaterialInput0` to `4` (`_roleInputs`) and the standard block with its draw word, the interface
    of the shipped programs of its blend class (`clusteredDrawBits`). A material with a custom surface or a vertex
    function draws its main pass in its own blend class by a library form of mesh_clustered that the episode's cook
    writes (`MeshLibrary/<name>.vert` and `.frag` and their `.pulled.` forms, `library_cook.dart`), with
    `shaders/library.json` as the index: every entry with the layout of its rows, its custom surface's samplers, what
    it reads of the vertex and whether its surface discards. The index also lists each form with its entries. The cook and the builder
    make a form's key with `libraryForm`, `libraryFormKey` and `depthLibraryFormKey` of mcsm_look's
    `library_form.dart`. `libraryDraw` (`library_effect.dart`) finds the form for the draw's key and mesh, the draw word
    of the standard block holds the entry's index from bit 16, `BufferMaterialMain` holds the entry's rows from
    `MCSM_material.parameters` with the agent's values by their runtime names and conversions and a moved transform's
    members made from its parts (`libraryBlock`) and a custom surface's samplers bind the material's inputs that hold
    their textures as `Sampler_sMaterialInput<k>`. A sheen sets its colour only in the forms with direct light, as
    the shipped programs that read its lobe power do: the cook turns the surface's `#ifdef LOBE_POWER` into a test of
    `LIBRARY_LOBE`, which mesh_clustered sets for ENV_LIGHTING, ENV_KEY_LIGHT and CIN_LIGHTING (`LibraryFile.parse`).
    The player's assets find the library forms in the cooked programs,
    unpulled and pulled and read each form's interface from its declarations, its specialization constants among
    them (`shaderRecordFromSource`). The cook writes every declaration that the index reads with literal values and
    checks the unpulled forms' rows and vertex inputs as the index reads them. A program that a pulled pass draws
    declares the static feature PULLED. Its form at 1 reads the vertex, the object and instance rows and a cascade
    pass's cascade from its cluster (`bodies/pulled.glsl`, whose rows a test of `tools/mcsm` keeps equal to the
    builder's). The pulled passes find it by the id of its form at 0 (`FramePrograms.pulled`). `bodies/standard_block.glsl` is the
    standard block, the values of a material drawn by the standard surface (`standardBlock` of mcsm_look's
    `standard_block.dart` fills it, a test keeps the two layouts equal). It has the exe's name BufferMaterialBase, the
    block that the pulled passes pack into their material rows and a pulled form reads it from those rows.
    `depth/gbuffer`'s static ALPHA tests the block's alpha as the exe's G-buffer stages do. A
    stage declares the inputs and textures of all its forms. A draw leaves out what its form does not read and the
    runner binds zeros there, or for a vertex input the builder gives another stream. A uniform block is declared only
    in the forms that read it. On Vulkan a block that a form declares and does not read takes a dynamic uniform buffer
    of the pipeline's layout. The draw binds no buffer there and NVIDIA's driver 610 crashed in
    `vkCmdBindDescriptorSets` (`post/depth_reduce` with NEXT, [engine](engine.md) "Open items"). impellerc's reflection needs a
    vertex stage's live inputs at consecutive locations. A build with `constants: defines` therefore fails on
    `particle/particle.vert`, whose forms leave inputs between live ones unread. `bodies/buffer_*.glsl` are the exe's
    blocks as the slice's `buffers.glsl` lays them out, which a test keeps equal. `PostDraws.effect` draws an effect
    with the samplers of its exe effect's records, `PostDraws.dispatchEffect` dispatches a kernel and `particleDraws`
    draws the particle effect with the exe program's sampler records;
  - S1's effects in the same folder, built into the app. An S1 episode's cook compiles no program:
    `mesh/mesh_four_lights`, the main pass of a mesh lit by four selected lights and the spherical harmonics, with
    SKINNED static in its vertex stage and the material's blend BLEND static in its pixel stage (0 opaque, 1 add, 2
    alpha blend) and `mesh/outline_hull`, the toon outline's hull, with SKINNED. The stages of the outlines' sets, the
    linear depth (`depth/view_depth`), the shadow casters (`shadow/caster`), the occlusion (`shadow/occlusion`) and
    the glow mask (`mesh/glow_mask`, `mesh/glow_emissive_mask`, `mesh/glow_emissive_max`) pair with the vertex stage
    of mesh_four_lights. The pixel stages of mesh_four_lights, outline_hull and view_depth compute at high precision.
    At medium precision the RTX 4060 Ti's Vulkan driver computes in 16-bit floats, where the squared distance to a
    light more than 256 units away overflows and the pixel turns black: Ep101 Wilderness Mine's ravine water and the
    characters on its bridge drew black on Vulkan and right on Metal, which computes at 32 bits either way
    (`$MCSM_DATA/evidence/water-040/sbs/`). The post passes draw over `post/screen_ndc.vert`: the glow chain in RGBM (`rgbm_encode`,
    `rgbm_glow_prepare` with OVER for the alpha-path sets' mask, `rgbm_blur`, `rgbm_glow_composite`), the depth of
    field (`dof_half_box`, `dof_blur_taps`, `dof_composite`), SMAA 2.7 (`smaa27_weights`, `smaa27_blend`), FXAA,
    the resolve (`scene_resolve`) and the occlusion's filter (`shadow/occlusion_filter`). The mesh stages draw pulled
    only: their vertex stages read the pools and the rows through `bodies/scene/pulled_vertex.glsl` and
    `pulled_rows.glsl` (whose rows a test of `tools/mcsm` keeps equal to the cook's), the material's values from the
    material table (`bodies/four_lights_params.glsl`, `outline_params.glsl`) and its textures as texture arrays from
    the bucket's table of 8 places (`bodies/pulled_table.glsl`, prismarine's `docs/areas/render.md`). A texture
    coordinate that does not change across a pixel's quad and lies within 1/1024 texel of a texel edge is read on the
    edge. Vulkan's perspective interpolation put such a coordinate a few ulps to either side: Ivor's open mouth
    (`skM1_ivor_mouthO`) maps its lower lip to v = 83/128 at every vertex, and its nearest samples took texel rows 82
    and 83 from pixel to pixel on the RTX 4060 Ti at Ep101's Town Fair (825.27 s), a speckle that looked like z-fighting,
    where Metal took row 83 throughout (`$MCSM_DATA/evidence/zfight/`). 132 of the base season's rigs have 4,253
    triangles with a coordinate of this kind, most of them in the O and Scared mouths, Jesse's among them
    (`sweep_s1_rigs.txt` there). The
    bodies over flutter_scene 0.24.3's GLSL are in `bodies/scene/`, the skinned one with the joints in a JointInfo
    block. `LookPrograms` (`look_programs.dart`) gives the builder their forms. Each program's Metal source is the
    one that the cook compiled before the move, but for the two branches that never run in `depth/view_depth` and
    `mesh/glow_mask` ([plan](../superpowers/specs/2026-12-03-one-shader-set-plan.md) D1). The pulled passes' culling
    kernels of both seasons are `compute/pulled_cull` and `pulled_cull_cascades`, which `FramePrograms` gives under
    the runner's ids (`FramePrograms.runnerIds`);
  - `lib/src/render/`: `Assets`, which implements `RenderAssets` and holds the pulled layout `slicePulledLayout`
    (the G-buffer, the cascades, the main pass and, by the prefix `localShadow `, each local light's shadow map),
    `FramePrograms`, the shared targets and the frame outputs. The runner is prismarine's `prismarine_render` (its
    `docs/areas/render.md`).
- `prismarine_frame` (prismarine, its `docs/areas/frame.md`) — the frame plan both seasons' builders make, the plan
  codec between the build isolate and the UI, the plan's JSON form (mcsm's stored plans carry the tag `planFormat`,
  `mcsm.s2frame/1`), the GPU scene's rows and the cook's data model.
- `packages/mcsm_particles` (pure Dart) — `gameapp.dart`: GameApp.exe's emitter parameters, emitter update, bucket
  simulation and streak and sprite fill (`minecraft2.dart` is S2's, [s2](s2.md)); `mcsm_game`'s `RuntimeParticles`
  steps S1's emitters on the game's frames.
- `tools/mcsm` `cook --programs` — on an S1 slice it removes the programs that earlier cooks wrote into it
  ([pipeline](pipeline.md) "Cooking").
- `apps/mcsm_player/lib/src/app/session/look_plan_maker.dart` — S1's plans in the player, on the build isolate, behind
  the look host S2 shares.

## How it works

### Frame and camera

- Look maths runs in the Telltale frame (F = diag(1,1,−1)); quaternions follow the exe's convention, not
  vector_math's `rotated`.
- The light composer is S1's own Lua in the game session, not a Dart copy.
- LightEnv samples at the agent's `Render LightEnv Node` joint ("head" by default); lightmapped sets get no LightEnv.
- An agent's `Render Axis Scale` × `Render Global Scale` scales its meshes about its origin in every pass, a skinned
  agent's through its joints, and its caster box and LightEnv point once each, on a copy of the world that the frame
  source keeps for the frame ([shadows](../formats/telltale/visual/shadows.md) "Type 3"). World Chicken Zombie's
  chickens draw at 2.2 this way. A Text2 agent's text does not take its render scale: Skyland Town's Inn sign
  (`obj_signInn`, Render Axis Scale 1.8 × 1.75) scales its board and leaves its letters at their Text Scale.
- The projection is the exe's: vertical FoV·π/240, 16:9 with bars in episodes; menus fill the window's shape.
- The game's RenderDelay holds presentation: a held frame shows the last drawn and a capture builds the second before
  each shot.
- Skies and alpha modes 5 and 8 draw additive; per-camera clip planes come from the camera agents.
- A camera's `Exclude Agents` leaves each agent it lists out of that camera's view (main pass, glow, occlusion and
  outlines), while the agent still casts and what hangs from it still draws ([materials](../formats/telltale/visual/materials.md)
  "Exclude Agents"). Next Time On's lineup, the temple hub's Reuben and the cottage's wall use it.
- At a render scale under 100 % ("Render - Scale", [design](../superpowers/specs/2026-11-19-render-scale-design.md))
  the 3D scenes up to the first UI scene are built at the work size on targets tagged `@w` and scaled up into the back
  buffer by our upscale program (`upscale_pass.dart`, rows, then columns; S2's frames scale through it too). The UI
  scenes draw over it at the view's size. A build without our programs draws at the view's size.

### Passes

- The occlusion pass is the frame's opaque depth prepass. It draws every set's depth first (`shadow/occlusion_depth`:
  the alpha test, no colour) and then the sets' surfaces under an equal depth test without depth writes, so the caster
  loop runs once a pixel. With the depth in draw order it ran for every surface over a pixel: on the RTX at 3840 x 2160
  the pass took 8.2 ms p50 and 12.0 p90 in the Redstonia escape, 3.4 and 7.8 split. Its second output is the depth of
  field's linear depth, and the glow mask draws only the glowing sets over its depth. In the light of a look a set that
  takes nothing from the pass draws its depth alone, and `post/view_depth` makes the linear depth of all sets from the
  depth buffer. The sets without an alpha test have a form without the discard (`SOLID`) and draw first. A character
  there has one value for each texel of its skin (`TEXELS`), the mean of eight places with one gather each, and the
  filter's passes run only in a frame with another receiver.
- A pixel of the occlusion pass walks only the maps that its cell lists (`shadows/occlusion_cells.dart`). Each shadow
  light has a grid of 32 × 32 cells in its light's plane. A map is orthographic along its light, and the points whose
  taps reach into its tile form a rectangle in that plane. A cell lists each map whose rectangle it meets inside the
  ball around the eye that holds every visible point, with margins far over the float32 rounding of the shader's dot
  products. The maps that a cell leaves out add 0 to the occlusion, which keeps the buffer the same to the bit. The
  cells reach the pass in a texture of one row per light (`occlusion_cells <view>`, filled from a role through a ring of
  three blocks), and texels 2 and 3 of the light's row of `TtShadowInfo` hold the rows that take a point to its cell.
  The occlusion buffer's write at a receiver comes from a loop over the lights that it receives, with each light's
  number of maps in its row. A map whose taps all leave its tile is left before its tile reads. The smooth filter
  reads the 3 × 3 texels of a map that lie inside its tile as four gathers of 2 × 2 texels. On the M2 Pro at 3024 ×
  1890 the escape's occlusion pass went from 9.1 to 5.3 ms p50 with the early exit. On the RTX 4060 Ti at 3840 × 2160
  the cells took the escape's occlusion pass with its filters from 2.3 to 1.2 ms p50, 0.2 ms over the pass without
  its caster loop (perf.md "S1's GPU passes").
- The main pass draws over the occlusion pass's depth (`look_prepass_main.dart`). Its opaque sets draw a twin that
  tests equal and writes no depth, which shades one surface a pixel. The outline hulls, the blended sets and the
  particles keep their own states over that depth. The glow mask draws before the main pass, as the main pass then
  writes that depth where hulls and blended sets draw. A frame whose main draws are not the occlusion pass's sets and
  hulls in their order, or whose set draws with another depth or blend state, keeps the main pass's own depth. On the
  M2 Pro at 3024 × 1890 the escape's main pass went from 6.4 to 5.0 ms p50.
- The full-screen passes after the main pass clear the target that their draw writes whole. The M2 Pro showed no
  change in their times.
- Shadows: every type-3 and type-9 light, up to 12, draws per-caster 1024² orthographic maps into a shared atlas.
  Receivers read a screen-space occlusion buffer filtered by S1's FX_OcclusionFilter and casters write a slope bias.
  Agents out of the view draw nothing but still cast.
- The view test keeps an agent while one of its material spheres meets the view. They are placed by its world at the
  bind pose and grown by 1.1 × 1.5 for a skinned mesh. Two tests over the exe's keep more agents in the view
  ([shadows](../formats/telltale/visual/shadows.md) "The view test is the unposed mesh box without the render
  scale"). A render-scaled agent is in the view when a sphere scaled with it meets the view. Ep102's title
  (`obj_logoMinecraftSM`, Render Global Scale 3) was dropped while half of it was in the frame at 253.3–253.5 s and
  then popped in. A skinned agent is in the view when the sphere around its posed palette box, the box of its shadow
  casters, grown by half, meets the view.
- Shadow edges are smooth by default, a choice of look over the exe's. The occlusion pass weights each map's
  compares of the 3 × 3 texels around a pixel by two bilinear compares a texel apart (`TtSmoothLit` in
  `shadow/occlusion`), without the exe's 4 taps rotated by `random_lookup`. Its rgb then holds the view-space normal's
  y and x at every receiver, also under a projector that follows the shadow light, such as the Town Fair's
  `light_ShadowEntrance_GOBO` on the characters. In the exe the projector's rgb sets FX_OcclusionFilter's tap weights
  to 0 there, and the noise and the map's texel steps stay unfiltered
  ([shadows](../formats/telltale/visual/shadows.md) "Type 5"). FX_OcclusionFilter takes 8 nearest taps 1.5 steps
  apart. Across an edge they reach the exe's 6 steps, along it up to the view's height over 720 lines times that, by
  the direction of the occlusion's differences that far apart. A tap counts while its depth in the centre depth's
  target lies within 0.5 % of the centre's plane and its normal is close to the centre's, which keeps a hair strand's
  lit underside out of the forehead's shadow below it. At 3766 × 2061 the map's texels are about 8 pixels wide on
  Jesse's face at the Town Fair and their steps along the edge about 19 pixels long. The graphics option
  "Render - Shadow Edges" at 1 (Original) draws the exe's taps and filter.
- Glow is S1's glow pass on unclamped HDR whenever FX Bloom Intensity > 0; toon outlines draw from converted hull
  primitives. SceneGlow's mask blends with MAX ([post](../formats/telltale/visual/post.md)), which the GPU API lacks:
  the mask's alpha-path sets draw in their own pass (`glow_over`), where each fragment in front of the opaque linear
  depth writes its g at depth 1 − g and GlowPrepare takes the larger of that and the opaque mask. The MAX pass runs
  when the overlay's cook has its programs (`glowMaxCooked`: the mask's among the pulled programs in `cooked/shaders/`,
  GlowPrepare's among the plain ones in `shaders/`); a slice cooked before them screen-blends its alpha-path sets
  (`g + m − g·m`). Against the exe the MAX pass takes Town Fair Hall's back wall under the spotlight cone from a mean
  difference of 17.1 levels to 0.6 and Forest Chasm's beam from 29.2 to 4.5
  (`$MCSM_DATA/evidence/glowmax/sbs/`).
- Post: depth of field, FX Color and FX_PostColor (including the filmic tonemap of Tonemap Type 2 scenes), then SMAA
  1x, or FXAA where the prefs pick it, as the last 3D pass.
- Render Quality comes from S1's own Project.lua; at level 1 only the DOF switches are applied
  ([decisions](../memory/decisions.md)).
- A pass's rows reach the UI isolate's runner in the builder's order (prismarine's plan codec sends the order whenever
  the row ids change) and S1's pulled passes keep that order ([one-builder spec](../superpowers/specs/2026-11-24-one-builder.md)).
  A UI scene's fill at Render Layer 9999 covers the pause menu's buttons and texts while it fades and the key art's
  dome draws in its place every frame ([materials](../formats/telltale/visual/materials.md) "Render Layer").

### Texture packs

The prepared textures of a player's texture pack ([pipeline](pipeline.md) "Texture packs") lie on top of the slice's
overlays, so each reader of `textures/<stem>.ktx2` through the slice gets the pack's file. These are the unpulled draws,
the lookups, the texts, the particles, the read-ahead and the preload schedule.

- The pulled draws of S1 and S2 take their textures from the scene's cooked arrays. `RenderHost` gives the runner the
  replaced textures with the size, format and mip levels of each file when the session opens (`replacedTextures`,
  `Pulled.replaced`). As a cooked scene is read, its replaced textures of one form make arrays behind the cooked ones
  (`CookedScene.replacing`), which `Assets.texture` fills from the pack's files. They load with the scene's arrays ahead
  of its first draw. An array whose layers are all replaced does not load. No scene is cooked again.
- The format is BC7 as stored in S1 and through the sRGB view for S2's colour textures, as for the game's own files.
- Draws share a bucket with replaced textures as with cooked ones. A file bound on its own would take a draw call of its
  own. The replaced layers of an array that still has other layers in use stay in memory.
- The UI reads a pack through `overlayTextureFile` and `packTextureFile`, also for font pages and the pictures of play.
  A picture is scaled to the size of the texture that it replaces, since the widgets cut it by pixels. A pack changes the
  UI's textures without more detail in them. The UI reads S2's season for its kit, so a pack for an episode alone does
  not change it. The main menu's kit reads a pack when the menu loads.
- The textures that a mod's `borrow.yml` takes from another episode go the same way, beneath the packs
  (`SliceOverlays.lentTextures`). They read from that episode's overlays in the game folder and take no space on the
  disk. One with the same bytes as the episode's own is left out. Original Game Fixes gives Ep103 242 of them, 5.4 MB
  more than its own copies, and finding them takes about 50 ms as the session opens.
- Our own art of the UI mod, such as S1's episode art and the pads' glyphs, is a PNG and no texture of the game. A pack
  does not replace it.

### Special draws

- Render to texture: a texture instance with a `Render Camera` samples that camera's picture
  (`look_render_textures.dart`, [materials](../formats/telltale/visual/materials.md) "Render to texture and camera
  Exclude Agents"). The picture is drawn before its scene's own view as a main view of the scene: its lights, shadows
  and the camera's Exclude Agents, the main passes alone, the shown camera's exposure and FX Color, into `@rtt<w>x<h>`
  targets Render Size wide and the shared shadow atlas. A view is drawn while a shown draw samples it; the exe draws
  every one every frame, which gives the same picture. A Render Camera a chore clears leaves it the camera it had. Next
  Time On's panes, the temple hub's night cross-fades and the End mansion's split screen use it.
  The shadow passes of such a view have the view's name behind their own (`shadow_maps rtt …`, `occlusion rtt …`). The
  runner keeps the buffers of a pulled pass by its name, and two passes of a frame with one name write over each other's
  counts (`test/render_texture_views_data_test.dart` in `mcsm_game`).
  A set that shows such a view keeps its shipped program and blend under a look, as the panes of the amulet let the
  coloured stone behind them through.
- Stage duplicates (`look_duplicates.dart`): of two rigid agents in one place that show the same blocks through other
  meshes, the later in the scene's agent list draws eight 24-bit depth steps further back (its FrameInfo's depth row
  moved) and the earlier one's coplanar faces win as in the exe ([shadows](../formats/telltale/visual/shadows.md)
  "Equal-depth surfaces"). Ep104's launcher at `cs_launch_4` 11.33 s with both agents shown is byte-identical to the
  Blocks agent alone, as the exe's frame is (`$MCSM_DATA/evidence/exechk/sbs/dup2_both_vs_blocks.png`).
- Render 3D Alpha's depth pre-draw: a set on the alpha path of an agent with Render 3D Alpha draws once more ahead of
  its colour sets, depth only ([materials](../formats/telltale/visual/materials.md) "Render 3D Alpha's depth
  pre-draw").
- Text2 draws in its own Text Render Layer; world text (WorldXYZ) is single-sided unless Text Double Sided. Each UI
  scene and other drawn 3D scene is a layer over the shown one, with its own camera, look and depth, in the exe's
  order.
- Particles: `module_particleemitter.prop` agents and `module_vfx_group.prop` groups step on each game frame's dt.
  A group is owned by its agent and hidden with it and bone emitters are one frame behind as in the exe. Each draws
  in its own scene's frame, without fog.
- Chore texture values (kinds 0x10–0x1f) swap and hide texture instances and drive texture matrices; each texture
  samples with its own address modes.

### Corrections of the original games

The mod Original Game Fixes corrects faults that the shipped frames have (`docs/quirks/`). `SliceIndex.fixes` says
whether it applies. It is false without the player's mods, and the plans are then the shipped ones byte for byte.

- **Soft clouds** (`builder/look_clouds.dart`, `materials/cloud_shape.dart`, `mesh/mesh_cloud_soft.frag`). S1's cloud
  meshes are layers of boxes whose vertex alpha ends at 0 on their upper side. Seen from above such a box is a flat
  rectangle, from its own height a wedge. With the corrections a blended set whose texture starts with `tile_clouds`
  draws as mist in that box. `CloudShape` makes an image of the layer from above when its mesh is first drawn, with the
  density, the thickness and the height of each place. A cloud thins out to its edge and has lumps. The pixel stage
  steps along the view through that image, from the side of the box to its other end. The mist over the height of a step
  is computed exactly, so a view straight down takes one step and one along the layer up to eight. The block
  `CloudSlab` holds the way from the frame to the mesh and is written in each frame, as the layers drift. The light is
  the scene's own on a side towards the camera. Within 45 metres of the camera a cloud fades out.
  A layer of small blocks, such as that of the temple hub, keeps its shipped form from below. A layer with wide slabs is
  soft from all sides. Layers without upper sides, such as `obj_cloudsMoving`, and additive ones stay as they are. Under
  a look with its own sky the clouds have the colours of that sky and stay solid from below.
  The five layers over each other in the free fall at 57 s add 0.7 ms to the frame of an RTX 3090 at 3840 by 2160 with the
  preset High (13.0 and 12.3 ms, three pairs of runs in the player). Other scenes with the corrections take the same time
  as without them, the attack on Redstonia and Beacon Town among them. Not measured: the shipped look on that card.

- **Shafts of sunlight** (`builder/look_shaft.dart`). An additive or blended set whose texture starts with
  `tile_sunBeam` is a folded ribbon of faces. The light is twice as bright where two faces lie over each other, in a thin
  seam or in a wide band. With the corrections a stencil test with a number for each shaft lets it light a pixel once.
  Two shafts still add up. The program is the shipped one.

- **Leaf blocks of S2** (`builder/leaf_sway.dart`). The vertex function of the plants pushes each face along its own
  normal, by 0.04 metres for each unit of the strength in the material. The faces of a leaf block part at the corners,
  by 0.16 metres at the strength 4 of most trees. With the corrections a material whose base texture starts with
  `tile_leaves` has a strength of 0.8 at most, near the camera and far from it, which is half a texel. All passes read
  the values from the same rows of the library entry, so the shadows and the depth follow. Grass and flowers keep their
  sway.

- **Outline hulls** (`builder/look_outline_plan.dart`, `mesh/outline_hull.vert`). The hull of an outline is behind its
  mesh by a share of the depth of the screen, a way that grows with the square of the distance. Under a steep camera the
  ground is nearer than that and hides the band at the lower edges of a figure. With the corrections the way is between
  0.04 and 0.3 metres. The least one keeps the hull of a thin part, such as an eyelid, out of the face behind it. The
  most is the depth of a limb and hides the hulls between the parts of a body.

- **Panes of glass** (`builder/look_panes.dart`, `mesh/mesh_thin_box.vert`). A window of S1 has a thin box for each
  block, and the rims of the boxes draw as bright lines between the panes. With the corrections a blended mesh of boxes
  draws without its rims when its texture starts with `tile_glass` or `tile_windows` and it is at most 0.1 metres thick.
  The row `detail_move` holds the thin side for the vertex stage. In S1 the rule holds for the eight meshes
  `obj_glassWindowSingle*`. The other windows are boxes of a full block.

- **A noisy skin** (`_noisySkins` in `builder/texture_filter.dart`). In the skin of S2's prismarine soldiers every texel has
  a shade of its own, and its shapes are squares of two texels. With the corrections the sampler starts at the second
  mip level. Each square then has one shade, and the texels are as large as those of the other figures. A linear filter
  blurs the shapes too. The mask of the glowing eyes keeps its first level.

- **Detailed distant textures** (`farSampler` in `builder/texture_filter.dart`), a setting of the player's and not a
  correction, "Render - Distant Textures" at 1 or 0. By default a look has them and the shipped look does not
  (`PassSet.smoothFar`). Both games read the nearest texel of the nearest mip level, which they
  pick by the longer side of a pixel. A floor at a flat angle thus loses its pattern in the distance, with a line where
  the level changes, and hanging vines become solid. The setting reads up to 16 places along the longer side and takes
  their mean. The texels close by stay hard. Skins and the interface stay as they are. Against frames with nine times
  the pixels, six frames of Ep106, Ep108 and Ep205 come 2 to 27 % closer where it works. At 3840 by 2160
  with the preset High the GPU of an RTX 3090 needs less than 0.1 ms more a frame for them, in the swamp, the temple
  hall and Beacon Town.

- **A full shadow atlas** (`fitShadows` in `builder/shadow_cells.dart`). The atlas of S2 has 16 layers. A frame whose
  lights ask for more gives the last ones in its list no shadow, and their shadows snap in when other lights leave the
  view. With the corrections the shadows that ask for the fewest texels take a quarter or a sixteenth of a layer until
  all of them fit. The atlas keeps its size. A light that gets its whole layer back has a sharper shadow from then on.
  Not measured: the time that the shadows beyond the sixteenth take. The entrance to the third ride has up to four.

### The extended range

- `RenderPrefs.extendedRange` is set while an output pass shows HDR ([design](../superpowers/specs/2026-12-01-hdr-output-design.md)).
  The targets after the grading then hold half floats and the grading continues its tone curves past their white
  point on their slope and drops its upper clamps. S2's FinalResolve draws the effect `final_resolve` with its
  specialized feature EXTENDED_RANGE, without the levels' clamp at 1. S1's resolve copies the layer without its clamp
  where no glow runs, while the glow's composite takes its input at 1 and below and keeps the glow above 1. SMAA's
  edges read the picture clamped and rounded to 8 bits as SDR holds it (`smaa_edges.frag` mode). Without the extended
  range every plan is the same, byte for byte.
- A look's own grading keeps the white of a wall where the SDR picture has it. Only light above 1 before the grading,
  such as a lamp or the sun on metal, goes on above white (`lookBend` in `post_color.frag`). `LookInputs.extendedRange`
  tells a look's passes. The vibrant look then gives a block that glows itself more light (`compose.glsl`), but no beam
  of light on a wall.
- S2's particles take their colour as four floats after the corner (`ParticleLayout.wideColour`), which keep the
  channels above 1 that the fill's byte clamps and the byte's steps up to 1. A glowing S2 bucket has that colour
  multiplied by `Render - Particle Gain`, which the HDR mod sets from its Glowing Particles row (400 % by default).
  `particle_glow.dart` decides which buckets glow: a sprite whose name marks fire, sparks, embers, glows, lightning,
  lava, enchantments, portals, flashes, spells or teleports and not smoke, puffs or dust, drawn over or added, not
  multiplied or subtracted. The fog's term of the Particle program is not scaled.
- This lift is ours, with no source in the exe: Minecraft2.exe's torch flames are below white in its data beside torch
  heads far above it. S1's particles are not lifted; their colours reach 2 in display values and S1's flames pass
  white without a lift.
- S1's light bleeds past bright edges in the extended range, where its depth of field and SMAA mix the range above 1
  into the neighbours, as light spills on a real display. The bleed stays as it is.

### Looks of build-time mods

A build-time mod can light the surfaces of the shown 3D scene and draw the glow in the place of ours. It registers a
`FrameLook` with `FrameLooks` in the build isolate (`packages/mcsm_look/lib/src/render/frame_look.dart`) and the
player's option `Render - Look` selects it by its id. Without the option the frame plans are the shipped look's byte for
byte. A look has three pass points. `afterOpaque` runs between the opaque surfaces and the blended ones. After the main
pass `beforePost` adds passes such as a bloom's and `compose` adds the draw that writes the scene with the look. The depth of field and the scene's own grading (FX_PostColor) read that
result, as they read the shipped glow's.

`LookInputs` gives the parts of the frame by role (`FrameInput`): the scene's colour, the depth, the linear depth, the
glow mask and one texel of exposure that the runner keeps from frame to frame. A frame in linear light also has the
moment shadow maps, the key light's cascades and the light grid as textures. `LookInputs.view` is the camera and
`LookInputs.light` holds the key light with its cascades, the list of the local lights with the bits of light group 0,
the scene's fog, its ambient light and its tint (`look_light.dart`, filled in `builder/effect_look_light.dart`).
`LookInputs.volume` declares a 3D texture that compute stages write. `LookInputs.drawInstances` draws strips of four
vertices, whose vertex stage makes them from the number of the instance. `reset` is true at a camera cut, at a change
of the scene and after a frame without the look. The inputs also hold the scene's file, the camera's exposure and the
stops by which the scene's grading brightens a middle grey (`middle_grey.dart`). With a look S2's main pass writes the
glow mask into a target of its own and keeps the G-buffer.

Both seasons' builders have the pass points, S2's in `builder/effect_look.dart` and S1's in
`builder/look_mod_passes.dart`. S1's scene colour holds display values, which `LookInputs.displayValues` says. The look
turns them into linear light for its work and back at its end. S1's look reads the main pass's colour in place of the
resolve, which clamps at 1. Only the shown 3D scene takes the look. The UI scenes, the scenes drawn over it and the
render textures keep the shipped steps.

A mod's programs are an entry of the player's `prismarine.yaml` and its asset folder joins `FramePrograms.outputs`.

The surfaces of a look (`FrameLookPasses.surfaces`, `surface_look.dart`) are for S2's scenes. They give each material
physically based values and each scene the strength of its lights. A diffuse or specular standard material under the
clustered lights then draws its main pass with the pixel stage `mesh/mesh_lit` in the place of `mesh/mesh_clustered`,
characters in their rigs among them (`builder/lit_effect.dart`). A material with a vertex function, such as leaves in
the wind, keeps the vertex stage of its library form and takes the same pixel stage. The custom surfaces of the game's
water take `mesh/mesh_water`, and those that amount to a standard surface take `mesh_lit` too (see "Standard forms"
below). Other custom surfaces such as lava, unlit skies and the UI views keep the shipped programs. The values are in
bits of the standard block that the shipped programs leave at zero (`SurfaceBits`) and the light is in rows of
BufferScene that only the exe's line drawing and its old fog read (`SurfaceLight`, `bodies/look_values.glsl`). Other
surfaces than the last frame's make every mesh draw anew (`takeSurfaces`).

The constant `FORM` of `mesh_lit` leaves out what an opaque block or an opaque plant never needs (`litFormOf`). A block
is a material whose table entry has no glow, no glass, no part of a texture that glows and no atlas, over a texture with
a range of brightness. A plant is the same with light through its leaves. Every other material draws with the form 0.

`mesh_lit` works like this.

- **Texels** (`bodies/lit_material.glsl`). The brightness of a texel gives its height and its roughness, linear from the
  darkest to the brightest texel of its texture between the two values of `materials.yml`. `texture_range.dart` reads
  the two ends from a block's texture of up to 256 texels a side when its first draw is made. The standard block holds
  them in the unused half of the normal map's transform. In an atlas of many blocks (`mixed`) a texel compares with the
  mean of the 16 texels around it. The bright texels of stone and bricks mirror the sky and the joints stay dull for
  this reason. Grey blocks of an atlas count as stone. Its specular map gives gold, iron, copper and glazed clay their
  roughness and metalness (`litMixed`). It is black, or white in the sea temple, where the artists drew nothing. The
  normal maps of the atlases are flat but for a few blocks, thus flat texels keep the bevel. A texel is flat but for a bevel of a quarter of a texel towards a neighbour of
  another height. The shader reads the four neighbours and derives the bevel from the place inside the texel. A normal
  map from the cook would need sixteen texels for each texel of the texture to hold the same edge and would miss the
  textures of packs. The bevel fades out where a texel gets smaller than about three pixels.
- **Sides without area in the texture** (`litTurned` in `bodies/lit_types.glsl`). Thin sides, such as those of the
  enchanting table's corners or of a book in a shelf, have one row or one column of texels stretched over them. The way
  to the middle of a texel or of a shadow's cell divides by the area of a pixel in the texture, which is 0 there. The
  GPU's rounding of the coordinates makes it a tiny number that differs in every pixel, which drew bright specks from
  far away places of the baked map. An area below the rounding counts as 0, and the pixel then takes its own place. The
  choice of a texel takes the upper one where such a side is on the edge of two (`litUpper`). 800 of the 16,951 meshes
  of the base season and 502 of the 13,254 of S2 have such sides. Metal draws them exactly, thus the defect shows with
  Vulkan alone. A test on the Mac adds an error of one unit in the last place to the coordinates.
- **Normals.** The highlights and the reflection take the full bevel, the diffuse light of the sun and the lamps a third
  of it and the light of the surroundings none. The mean diffuse light of a side stays that of a flat one
  (`lit_relief_test.dart`). The colour of the texture is not changed.
- **Lights** (`bodies/lit_light.glsl`). The diffuse terms are the shipped ones times the look's factors. Each light adds
  a GGX highlight. Leaves add a little light from behind. The reflection is a sky of three colours with a skyline and
  clouds, scaled by the light of the surroundings at the surface. A capture of the scene's sky dome would need a cube
  map with a filter per scene.
- **Reflections of the scene** (`SurfaceLook.reflections`, `builder/look_mirror.dart`, `bodies/look_mirror.glsl`). A
  surface with a roughness below 0.75 shows what is on the screen in the place of that sky. `look.panes` holds the sides
  and the depths of the water and the panes, which the opaque depth lacks. `post/mirror_trace.frag` marches one ray for
  each cell of a grid of 540 lines through the depth of the opaque scene. A crossing is refined by halving, and a thing
  is taken for solid some way behind its front, more in the distance. Rays leave only from water, from panes and from
  the opaque surfaces that the main pass of the last frame marked in z of the glow target (`look.marks`).
- **Rays without holes.** A ray that gets out of sight or leaves the screen shows a guess. `post/mirror_smooth.frag` gives
  each cell the kind of most of its neighbours on the same surface, and near a border of both kinds a second ray with a
  weight. The two images blend over several cells.
- **One direction for a side.** A texel of the base texture takes one ray and shows the mean of the area that it covers.
  All texels of a side mirror the scene in its one flat direction, so neighbours differ only by their colour and their
  roughness. A lean per texel had turned glass into noise. The computed sky keeps the texel's bevel, except on a pane.
- **Copies of the scene.** An opaque surface reads the copy of the last frame at the place that the point had there and a
  blended one the copy of this frame. The first frame after a cut has the computed sky on opaque surfaces for this
  reason. A ray beyond the screen takes the blurred edge of the frame, the farther it goes the less, and the computed sky
  for the rest. One towards the camera has the computed sky alone.
- **Shadows of the sun and the lamps.** The blocky style reads a shadow at the centre of a cell and takes it as whole
  light or whole shade. A cell is a texel of the base texture, or the part or the group of texels that is closest to the
  look's cells per block. A pixel that covers more than about one cell takes the mean of four cells inside it, which
  keeps the edge sharp at a flat view of the ground. The sun compares with the depth of the cascades
  (`compute/cascade_depth.comp` copies the first sample of the cascade map). A lamp with a shadow map reads its moments
  at the full size and cuts them at one half. That costs one read of the moments for each lamp near the camera, like the
  shipped shadow, and four far away.
- **Glass in the sun.** The shipped shadow maps have no blended draw, since blended materials have no pass of type 5, and
  an opaque draw casts whole whatever its texture shows. In a look a see-through pane whose `glass` has a `shadow` draws into
  `glassShadow` (`builder/glass_shadow.dart`, `depth/glass`), a colour and a depth beside each cascade. A texel gives the
  light its colour by its alpha. The frame and the gleams of a pane, which have more alpha or are brighter than the rest
  of the texture, stop it. Only the pane nearest to the sun counts. A point behind it takes the colour as a factor of the
  sun per cell. A draw with a rig's light takes the lightest of four texels, which leaves out the gleams. A look reads the target by the role `FrameInput.glassShadow`, which is null in a scene
  without such glass.
- **Shadows on characters.** A draw with a rig's light reads the soft shadows of the sun, of the lamps and of the rig at
  the centre of a texel of the skin, which gives each texel one shade. A face is 8 texels wide. The shadow of a body on
  itself has a few levels and a largest share (`shadow.skin` and `shadow.skin_levels`), which keeps the brows, the eyes
  and the nose readable. The way from one level to the next is as long as the level (`litSkin`). A step makes the texels
  of a character that moves flash, and turns the rounding of a shadow close to it into speckles. What stands farther
  than a unit of length towards the sun, such as a house, takes the whole sun by eight compares over the texel. The ambient
  occlusion has a power of its own on characters (`light.skin_occlusion`).
  A character's part with a custom surface that has no standard form keeps the shipped light of its library form, which
  reads a shadow with a soft edge. Its lamps have no shadows for this reason (`_openLamps`), and those of the sun and of
  its rig stay soft.
- **Standard forms** (`materials/standard_form.dart`, `builder/mesh_draw_forms.dart`). The cook gives eyes, golems,
  gauntlets and some walls a custom surface that computes the same as a standard one. `standardFormsOf` knows them by the
  names of their textures and parameters and gives the main pass a standard material in their place, with the emissive
  part that they have. The depth passes keep the surface of the cook, and so does every frame without a look. The table
  below lists the surfaces.
  A character that can change to a second texture, such as Fred, has a form for its rest before and one for its rest
  after the change (`StandardForms.restAt`). During the change it has the shipped light.
  The moving light under water on the walls of the sea temple and the shimmer of an enchantment are a second texture in
  the place of the specular map (`bodies/lit_moving.glsl`). A scene with `caustics_below` has the look's own web of light
  in the place of the first.
- **Characters without the scene's lights.** A rig with an `Intensity EnvLight` of 0 gives its members a program without
  the key light and the local lights. The look draws them by the same form, which skips the list of lights for such a
  rig. They have the rig's three lights, the ambient light at the rig's strength, times `light.faces`, and the values of
  the material.
- **Contact** (`builder/view_occlusion.dart`, `post/view_occlusion.frag`, `bodies/view_open.glsl`). A look has an
  ambient occlusion of its own in both kinds of scene. It takes the place of the HBAO chain and of its target. Two lines
  through the depth with four steps to each side find the higher of the things within 0.8 units. 16 turns of the lines
  come together in a mean of 4 by 4 pixels, which leaves out another depth. A surface reads it once per texel, at the
  middle of the texel, and turns it evenly to 0.38 of the light at a seam. Where the view hides the middle, the texel
  takes the mean of the eight places in it that the view shows. Steps would draw rings on a large plain wall.
  What the depth cannot show, such as the foot of a wall behind a ledge, comes from the cells of the bounce light. The
  word of an open cell tells which of the 26 cells around it are blocks (`gi_cells.comp`), thus one read is enough. A
  texel takes the distance to the next block that stands on its plane (`blockOpen`) where the view does not show the foot
  of that block. A foot that it shows has the shade of the view alone. The ground of many scenes is off the grid of the
  cells, and their shade ends before the seam there, which drew double lines along a cliff. A cell can reach a little past
  the side of its block, and a texel in this rim whose middle is hidden is at the foot of the block.
  The occlusion holds the depth in units of length, while the depth of `mesh_lit` is a share of the camera's reach. The
  factor holds for the light of the surroundings. It fades out where the sun or a lamp outshines them, as it looks like
  dirt on a bright wall. `light.occlusion` is its power. Characters have the power `light.skin_occlusion` and no cells,
  as a higher one draws dark patches under the hair.
- **Block lights** (`lamp` in `materials.yml`, `builder/block_lights.dart`). `lamp_places.dart` finds the blocks of a
  glowing texture in the triangles of a mesh, read beside the frames. Blocks that touch are one lamp, and a long row or
  a lake of lava is one per three blocks. A lamp in a wall is a wide spot before its face, which keeps its light out of
  the room behind. The lamps join the frame's light list after the scene's own lights, with their grid, shadows and air.
  A lamp within 2.5 units of a small light that the scene places has none. The budget of the option Block Lights goes to
  the lamps that are near and strong in the view, 16 with 3 shadows at medium and 48 with 8 at high. A lamp beside one
  of the eight characters nearest to the camera counts more (`LampPeople`). They fade over 0.4 seconds at its border and
  show at once after a cut. `light.blocks` of a mood is their factor. A table entry with `emissive` replaces the
  emission of the game's own data. A character whose rig leaves out the scene's lights takes the share
  `light.faces_blocks` of the glowing blocks. On every character of Season Two each block's light has a soft limit, half
  of the way to which it is as it was (`litSoftLimit`). A torch in a character's own hand would burn the face out
  without it. The value 0xffffffff in the exe's word for the painted bands marks a
  block's light in the shaders. Its highlight has an eighth of the strength, as the block is no point. A texel gets one
  shade from it.
- **Lamps that follow the story** (`glow` in `materials.yml`). Some things shine only while the story makes them glow,
  such as the Order's amulet, the gauntlets, guardians and prismarine soldiers. Their materials have the values
  `emissiveIntensity` and `emissiveColor`, which chores animate on the agent. `builder/lamp_glow.dart` reads them, and the
  lamp has that strength up to a factor of 2, that hue and the place of the mesh's joints. At 0 there is no lamp. A
  creature with its glow on several meshes has one lamp. These lamps have no shadow, as a hand around them would hide
  all of their light. In a relit scene of S1 the lamp follows the particles around the thing instead
  (`builder/look_glow_lamps.dart`, `lighting/lamp_halo.dart`). The gems of the amulet have such a halo (`fx_glowWhite`).
  Its puffs give the lamp their colour, and their area times their alpha gives its strength. Halos within 0.8 units are
  one lamp. Characters keep the game's own light for the glow where it has one.
- **Lights that ask for a lamp.** The four lights of a mesh in S1 are light at its corners alone, and a large piece of
  ground has few of them. A light agent that a mod makes can have the property `Light Look Lamp`. In a relit scene it is
  a lamp of the look as well, with its own colour, strength and reach, and without a shadow. Characters keep the light
  itself. The flash of a blast in a free fight is one (`mods/combat`, `blast.dart`). No light of the game has the
  property.
- **Made parts of a scene.** The meshes of a scene of S1 have their light in maps, and the lights that stand in the
  scene are for the figures. A mesh that a mod makes has no map. Its agent can have the property
  `Render Light Map Color`, the value that a light map would have everywhere on it (`AgentLook.lightMapColor`). Such a set
  draws in all as one with a light map (`ttLightmapped`), with the shipped look and in a relit scene: its light group is
  that of the scene, and the sun, the sky, the bounce and the air of a look reach it as they reach the floor. The programs
  read the value in place of the texel (`bodies/light_map.glsl`), less on its sides than on its top, as the maps have less
  on walls. The blocks of a free fight have the value of the map on the ground below them. No agent of the game has the
  property.
- **The clear way of a camera.** A camera that follows somebody can meet more leaves than it can go around. Its agent can
  have the properties `Clear Way To`, the name of the agent that it has to show, `Clear Way Height`, the metres above that
  agent's place, `Clear Way Radius`, the metres there, and `Clear Way Near`, a share of the depth of that place. The sets
  with an alpha test of each agent with `Render Clears Way` then lose their texels in two parts. In the whole frame those
  within that share of the depth go, and the last fifth of it is a fade. Nearer than the place itself they go in a cone
  around the line to it and around the line through the middle of the frame. The rims are a soft pattern. The mark is a 2
  in `mode.z` of the material's row, and the way is in the second and the third vector of `ViewInfo` and of the depth pass
  (`look_clear_way.dart`, `bodies/clear_way.glsl`). The shipped look, the relit one and the pass of the depth ahead of
  them leave out the same texels. The maps of the shadows keep all, so the shade on the ground does not flicker. A fight
  sets the properties once (`mods/combat`, `clear_way.dart`, `clear` and `clear_near` in the camera's values). No agent of
  the game has them. Only the renderer of S1 has the way.
- **Beams** (`beam` in `materials.yml`, `lighting/lamp_beam.dart`, `bodies/lamp_beam.glsl`). A beacon's beam shines along
  its whole length. A place takes the light of the nearest point of the beam, a floor that of a point as high above it as
  the beam is away. The colour is the one that the agent gives the beam now. A beam is one lamp of the budget, where it
  counts four times as much as a block, and has no shadow. In S2's light list its row has the way to its end where a spot
  light has its cone. The row has no strength for the programs of the game, which leave it out. A second row at the
  beam's lower end lights the air. S1's town fair has a beam of 13 parts with a colour each, of which the longest one
  gives the lamp its colour.
- **Wide beams.** The beams from the eyes of the Wither Storm share a plain white texture with other things, so the
  section `meshes` of `materials.yml` names their mesh (`SurfaceLook.lampOfMesh`). Such a cone fills its whole width with
  light. A surface and the air take the light of its edge, and within the cone the light is full. The air takes at most
  the light of `fog.lamps` 2 from it, as the cone has a draw of its own, and thick air would hide the scene. Only S1's
  relit scenes have these lamps, which cast no shadows.
- **Faked lights.** The game draws the light around some lamps as a smooth card. With `steps` in `materials.yml` the
  card draws in whole texels (`mesh/mesh_card.frag`), and its `lamp` lights the surroundings. `always` keeps that lamp
  beside a light that the scene places there. `hidden` leaves a card out.
- **Glow.** The second target of the main pass receives the glow in x and the share of a bright highlight in y.
- **Glass** (`glass` in `materials.yml`). A pane has a reflectance of its own and each block of it leans a little, with a
  soft wave in it. The reflection leaves out the light of the ground, which keeps the dark parts of the pane clear. The
  opaque texels of a see-through pane are its frame. The form GLASS of a see-through pane also shifts the scene behind
  it by a few pixels. It adds the difference between two places of `lookBehind` and leaves out what stands before the
  pane. Panes behind each other have dimmed that scene already, thus a pane adds 0.6 of the difference.

These are S2's custom surfaces with triangles that `mesh_lit` draws, by the first digits of their files in `surfaces/`.

| Surfaces | Form | Sets |
|---|---|---|
| `7ef7ae60`, `8c840e8d` | Texture times a colour, emissive map | Jesse's eyes and head, Petra, Jack, the gauntlets of prismarine, snow and obsidian, prison golems and zombies, ghasts, guardians, spiders, the giant enderman, the magma golems |
| `a453f680`, `16839c75`, `32d225e5` | The same at rest, with a second texture after a change | Fred, Vos in Ep205, the golem with the big arms, the glitching Admin and Colossi |
| `0c3bb3b1` | Texture with one alpha for all | Walls and floors of Romeo's arena and of the sea temple |
| `2b907ac2` | Texture with a normal map and a gloss | Ice and snow of the terminal montage |
| `c0f43330`, `0e8e1370` | Texture with moving light under water | Pillars, floors and fronts of the sea temple |
| `6d1616d9`, `b6e3688f` | Texture times a colour with a shimmer | The golden gauntlet, diving helmets |

These keep the shipped light.

| Surfaces | Reason |
|---|---|
| `6de24856`, `ec7ec06d`, `6c706e97`, `4c021f7e`, `8d860150`, `ce573af7` | Lava, which has a light of its own |
| `07e13400`, `86bfa2bb` | Enchanted swords. Their textures and parameters have the same names, but their glow differs |
| `e646af57`, `7a43d7ea` | Holograms and the see-through mouths of the glitching Admin |
| `2849cd16`, `ef947e9f`, `bb1c389d`, `9dcb3887`, `4fe99a05` | Enchanted ice, a white cut-out, a portal, a moving backdrop and blocks of light far away, effects that blend or glow |
| `96c1a5c0`, `156d4096`, `0e9f9440`, `12309667` | The bedrock that shows through a wall, glowstone dust, painted mountains |
| `c10d55a0`, `478cfeef`, `6d74ccce`, `0f1bb2ac`, `dac5bede` | Skies |
| The others | Beams, fire and sparks, impacts, the UI |

The surface `translated` is on the materials of the far versions of houses in `adv_beaconTownDamaged`,
`adv_beaconTownTwisted` and other sets, named `<mesh>_lod1_0` and `<mesh>_lod2_0`. No batch of a mesh uses one, thus the
houses draw with their standard materials alone.

`mesh_water` draws the six custom surfaces that all scenes of S2 use for their blended water. `waterSurface` tells them
by their two textures and their members (`builder/water_effect.dart`). The vertex stage and the material's block stay
those of the library form. `BufferWater` tells the shader the place of each member in that block and holds the look's
values.

- **Colour.** The water is clear and the old texture is off (`texture`). The way of the light from the surface to the
  opaque depth behind it takes out red first and adds the scene's own water colour. Water with nothing modelled below
  has the far plane or a distant background behind it and reads as deep water for this reason. A side that is not flat
  is falling water, which counts as a sheet half a metre thick and keeps a part of its texture.
- **Glitter.** Each texel of the surface, 16 per block, has a normal of its own that turns with the time and repeats per
  block. The sun and the lamps flash on the texels that mirror them. The cells double with the distance to stay above
  the size of a pixel.
- **Waves.** The two moving layers of the game's normal map and six sine waves tilt the normals of the reflection and
  of the refraction. No vertex moves. The mirror image takes flatter waves, one normal per texel near the camera. The
  reflected sky takes the fog's colour at the horizon and is never darker than a share of the key light, as a place in
  the shade reflects the sky too.
- **Caustics** (`bodies/look_caustics.glsl`). A web of lines between moving cells lies on the ground below the water in
  the sun. Each texel of the ground reads it at the place where its light came through the surface. It ends in the
  sun's shadow, on sides of blocks and with the depth. `caustics_below` puts it on every block of a scene that lies
  under water as a whole, such as the sea temple's outside.
- **Blend.** The pass `lookBehind` copies the opaque scene with its air before `mainOver` when a frame draws water or
  see-through glass. The alpha is the light that the water hides and the colour corrects the rest from the copy. Blended
  surfaces behind the water stay visible.

In a scene whose light is baked into its textures a look can give a light of its own (`SurfaceLook.bakedLightOf`,
`BakedSceneLight`, the section `relight` of a mood). It is a trial in the treehouse of S1. The builder
(`builder/look_sunlit.dart`) then draws the opaque meshes with `mesh/mesh_sunlit.frag` in the place of
`mesh_four_lights`, over the same vertex stage and material block. A block, a plant and a character without a glow, a
second texture or a shine of their own have a form of the program each (`SunlitForm`), which leaves out the parts that
they never need. Every other set draws with the form 0.

- **Sun.** Its direction is that of the scene's first shadow light. Two maps of 2048 texels a side hold every opaque set,
  one 48 units wide around the camera and one 320 units wide (`sun_near`, `sun_far`). The shadows take whole texels, as
  in S2. Sets that the table gives the shipped light, such as the sky, cast nothing. Neither does a set with an emission
  of 2 or more, such as lava, whose shadow would be a dark rim beside the brightest thing of the scene.
  The far map holds what stands still and stays from frame to frame. It is drawn again when a set comes, goes or
  starts to move, when the camera leaves its step of 16 units, and once in 128 frames besides. Large parts of a place
  that move are in it too (`_SunCasters.slides`), as the woods of a chase scroll past the camera and their shadows would
  end where the near map ends. So are characters of that size (`_SunCasters.giant`), such as the storm. The map is new in
  every frame with either. The near map has two
  layers of the same place. One holds what stands still around the camera and stays within a step of 2 units. The other
  (`sun_moves`) holds the characters and what moves, new in every frame, as far as their shadow falls into the view or
  into the air close beside it (`shadowInView`). The scene's own maps for the shade of the characters (`shadow_maps`)
  are drawn only where that shade reaches a character in the view (`shadowReaches`), with 512 texels a side in the place
  of the exe's 1024. A thing that moved counts as standing still again after 30 frames at rest, as a large one that
  moves slowly has the same pose in single frames. The maps of the lamps follow the same rules. A tool that draws one
  plan alone sets `LookPasses.wholePlans`.
- **Shade.** The sky gives light by direction. The baked map tells how much of the sky a place sees and keeps a share of
  its own colour in the shade, which stands for bounce light. A place in the new sun leaves the map's own sun out.
- **Leaves.** The depth of a place behind the first thing that the sun meets gives the light that falls through a crown.
  It turns the sunny side of a tree warm, also where its own leaves shade it.
- **Sky and air.** The look turns the scene into linear light after its last draw, in the same full-screen draw that adds
  its haze and its air (`LookInputs.takeLinear`, `Vibrant/light*.frag`). `LookInputs.displayOutput` asks `compose` for
  display values. The air takes the sun's shadow from the same two maps (`Vibrant/fog_inject_maps.comp`)
  and has the halos of the glowing blocks. `fog.clear` leaves out the light of air that is far from the sun in the view,
  which keeps dark places dark. Blended sets take the air of what stands behind them.
- **Block lights** (`builder/look_lamps.dart`, `bodies/sunlit_lamps.glsl`). The lamps of `materials.yml` have the
  strength, the falloff and the cone of S2's, and `light.blocks` is their factor here too. `relight.reach` widens them.
  A pool has the corners of a diamond, as light in Minecraft goes from block to block, and a deeper colour towards its
  rim. Each cell of the view has a word with the lamps that reach it (`builder/lamp_cells.dart`), 16 by 9 across the
  screen and 12 steps deep. A frame has 16 lamps at medium and 32 at high. Of them 6 and 8 have a shadow, a cube of maps
  in `lamp_shadows`. The camera's way through a room changes which ones they are, thus a shadow comes and goes within
  0.4 s in the middle of a shot, and a new lamp waits until one that fades leaves it a place, as the last one of the
  full list would go out at once (`LampShare.dark`, also for S2's block lights, whose share is in bits 16 to 23 of the
  word of the shadow's layer). Lamps of one kind over each other are one. A face has a layer for what stands still, kept
  from frame to frame, and one for the characters and what moves. A side takes one hard compare per texel. A character
  takes the eight places of its texels. A thing right before a lamp casts none far away. A character in the light takes
  a part of the baked light of the lamps too. A lamp behind the camera counts less for the budget, and one beside a
  character near the camera counts more. A lamp within 2.5 units of a light that the scene places does not light
  characters as far as `light.rig` leaves them the light of their rig. `relight.blocks_tint` gives all lamps of a scene
  another colour, as the mine of Episode 1 has orange torches. Of the lamps on things that move only the first has a
  shadow, as all its maps are new in every frame. In the attack on Redstonia four of them fly by at once.
- **Levels of light.** The light of lamps on walls and on the ground has one value for a square of `light.lamp_cells`
  to a block (`litWideCells` in `bodies/lit_texels.glsl`), and its sum steps by `light.lamp_step` stops (`litLevel`), in
  S1 together with the baked light of lamps. The step has a short slope, as a flame that flickers would make texels jump
  between two levels. Both are weak on purpose: they show close to a wall and not from afar, where a texel is smaller
  than a pixel. Characters keep one even shade per texel. Shadows and highlights keep their own cells.
- **Shadows of characters** (`builder/look_key_shadow.dart`). The light that shows the characters, the key light of
  their rig, has no place in the light of a room. The map `key_shadow` gives the ground and the walls its shadow. It
  holds the characters and what moves alone, thus a ceiling does not hide the light. The direction is that of the
  strongest light of the character nearest to the camera, or of the scene's shadow light. It is turned to between 20 and
  63 degrees from the way back to the camera and to between 9 and 30 degrees over the ground, where the shot shows the
  shadow. It is chosen at a cut and stays for the shot. `relight.key` gives a scene its own direction, such as the stage
  of the town fair's hall. `shadow.cast` is the share of the baked light of lamps that the shadow takes. It is 0 but for
  such a stage. A lamp of the scene behind a wall does not reach a character (`litSkinLevel`, `sunlitLamps`), as only
  the shadows of the own hair and arms are weak. The lights that a scene has for its characters alone keep their
  strength (`light.rig`) and their hue and throw no shadow, as nothing in the shot shows them. Shadows come from the
  sun, the moon and the lamps in view.
- **Texels.** The baked map is read once per texel of the base texture, at its middle. A map has one to six texels per
  metre, and the blend between them makes its shadows soft. `litHardLight` in `bodies/lit_types.glsl` compares the place
  with eight around it, up to 1.25 texels of the map away, and takes the darker or the brighter light by the side of their
  middle on which it is. The edge of a baked shadow then steps by the texels of the block, and both of its sides keep
  their brightness. An even slope, such as the pool of a baked lamp, stays as it is. The share of a baked lamp comes from
  the mean colour of these places, as the compression of the map makes blotches in it. `mesh_lit` reads the lightmaps of
  S2 by the same rule. A side without area in the base texture reads it at each pixel (`litTurned`, as in `mesh_lit`).
- **What stays dark.** Lights below zero take light from the baked map, as in the original game. The new sun does not
  light a window whose map is black. `relight.unlit` is the least light of the map as a share of the open shade. The map
  of the arrival in the Nether holds the shadow of the whole portal, which stands on the wall behind the broken one. A
  place that is nearly black in the baked map, or whose own lights are, takes
  little light from the lamps. The artists darkened things close to the camera to frame a shot. `lamplight` in
  `materials.yml` is the share of the lamps' light on a texture, which keeps a sign from looking lit from inside.
- **The scene's own lamps.** `light.lamps` is their factor and `light.lamps_tint` the factors of their red, green and blue
  in S2, for a room whose dozens of orange lamps would keep every mood orange (`lightEnvDataHigh`). The sky's lights, the
  characters' own lights and the lamps of the look keep their colour.
- **Baked lamps.** A baked place that is far more red than blue and out of the new sun has the light of a lamp.
  `relight.warmth` is the share of it that stays and `relight.lamp_hue` how much more red than blue it must be. Below 0
  all baked light is from lamps, as at a fair at night. The lamps of the table take the place of 65 % of it around them.
- **The colour of a place.** `relight.rich` is the factor on the saturation of the baked light, 1 as shipped.
  `relight.own_hue` is the share by which the sky's light takes the hue of the baked light at a place. A lilac evening
  or a cave with blue lamps keeps its colour with both of them. The bounce light takes the same share.
- **Colour plane.** Some scenes, such as the forest at night, have a colour that takes the place of the hue of every
  block (`TtColorCorrect`). In the relit scene it tints the hue of the texture, of plants by 80 % and of blocks by 40 %,
  which keeps leaves dark green. Characters, water and glass take it as in the original.
- **Mist.** `relight.mist` is the share by which the scene's own mist takes the hue of `relight.horizon`,
  and `relight.mist_share` is the share of that mist which stays. Clear air needs less than half of it.
- **Nearly solid sets.** A set of blocks without alpha that the game draws see-through at an opacity from 0.8 counts as
  solid (`_isSolid`). It has the light, casts a shadow and ends the haze, such as the ground of the temple hub.
- **Water, glass and reflections** (`builder/look_over.dart`, `mesh/mesh_sunlit_over.frag`). The main pass ends after the
  opaque sets in a frame that shows any of them. Copies of its colour, with four smaller mips, and of its depth follow, then
  the pass `main_over` with the reflections, the blended sets and the particles. The table must name the water or the
  glass, other sets keep their shipped form.
  - Water is clear, turquoise over shallow ground and deep blue over far ground. It bends and mirrors the scene, glitters
    in the sun of the relight and bundles its light on the ground. Falls show the streaks of their texture. The original water
    is opaque in many scenes (`fx_waterStill01` in 30, `fx_waterFlow` in 17). It counts as blended here, so
    it casts no shadow and has its ground. It writes its depth after the blended sets, by which
    the haze and the air end at it. So does a set of blocks that the game draws a little see-through, such as the ground
    of the temple hub, over which the haze of the sky behind lay before. The mood's `water`
    values hold. `relight.water` is the factor of the light that deep water sends back in its own colour, for a lake that
    has to stay blue under trees and hills which it mirrors. `materials.yml` has the others.
  - Glass mirrors the scene, in one flat direction for a side and one ray for a texel, and does not shift what is behind
    it. The copy of the opaque scene lacks the panes in between, thus a shift would emboss the things behind two panes.
    `refraction` in `materials.yml` holds for S2 alone. A pane whose `glass` has a `shadow` draws into the target
    `sun_glass` beside the sun's near map and colours the light behind it. A pane shows the light that it has in the
    original game where that is stronger than the look's, as glass can glow or stand for a window of a bright day.
  - In a dark scene water keeps the light that the original has for it, in a deep blue. It hides its ground in a fifth of
    the depth there, its waves shade it and single texels on their crests show the sky. The brightness of the scene's
    sky decides it (`dim` in `mesh_sunlit_over.frag`) and not the light at the place. The water on both sides of a
    shadow is of one kind for this reason.
  - Still water shows no texel of the original's texture. The meshes scale and turn that texture in other ways, and most
    of its moving frames have no mips. The look's own texels follow the grid of the blocks. A pond whose blocks lean by
    up to 18 degrees takes one normal straight up, as each block would else mirror the scene in its own direction.
  - `streams` in the water's values of `materials.yml` marks flowing water, such as a brook or a fountain. It shows the
    streaks of its texture on every side and has no web of light on the ground, and each side that leans is a thin
    sheet. The web of light on the ground of still water has the sun's share of the light at the place, thus a lamp
    beside it makes it weaker.
  - The panes of a mesh draw in the order of its file, which puts the inner panes of a booth over its front. The pass
    `over_panes` holds the depth of the nearest pane of each pixel. Each set of glass draws twice, first the panes
    behind the nearest one (KIND 3, without a ray) and then the nearest. The panes behind that have the order of the
    file among themselves. The clear texels of a pane take 12 % of the light of the sun and the lamps, as they would
    else make a bright sheet of a pane beside a lamp. S2's panes keep the order of their file.
  - A smooth opaque set, such as a metal, a gem or a window, draws a second time over itself with one ray per texel. It
    takes the place of the plain sky in the first draw. A set without a light map, such as a sword in a hand, shows no
    sky there and has no such draw. Without metal the roughness must be below 0.4, which leaves out all stone, and a
    side at a flat angle keeps the plain sky. A row of windows in an alley would else show torn pieces of the scene. The
    sheen of a block is at most a fifth of what it mirrors (`sunlitSheen`), and a rough one has no bright rim towards a
    low sun (`sunlitHighlight`).
  - A ray leaves out what lies in the plane of its own side. At a flat angle there is one ray per pixel, as the rays of
    two texels would meet things far apart and draw the texels as a pattern.
  - Each ray marches through the copy of this frame's depth, 24 steps with `Vibrant - Reflections` at medium and 48 at
    high. Without the option they show the plain sky.
- **Smoke and dust** (`dust` in `materials.yml`) take the hue and the brightness of the relit scene. Fire, sparks and
  explosions keep their own. The game also draws flames with the smoke's texture, thus smoke with bright particles in a
  darker scene keeps its light too (`_glows` in `builder/look_particle_plan.dart`).
- **Flames of torches.** In the original game the flame stands on the torch's head or in it, and both glow in one white.
  The look shows the colours of the head, beside which such a flame seems to burn behind the torch. `nearer` and
  `lower` in `materials.yml` bring it that many units towards the camera and down (`bringNearer`), thus it burns before
  the head.
- **Glowing windows and beams** get brighter themselves by `bloom.core` (`Vibrant/compose_glow.frag`), as the glow of
  the original game lies on them too. A stage beam or a projector's cone needs a high value, 14 in the hall of the
  town fair. The dark texels of a glowing block get less of it, and what lies behind a beam gets all of it. The
  texels of a glowing block keep their contrast and most of the hue that they have in the original, whose lamps get it
  from the light and the glow on them. A deep orange is clipped by a quarter, which makes lava hot and leaves it
  red-orange.
- **Characters** keep the light of their rig, one shade per texel of the skin. A shadow gives a texel the share of eight
  places in it that are in the shadow (`litPart` in `bodies/lit_types.glsl`), each in a row and a column of its own. The
  share changes evenly when the character moves. The shadows of the rig's lights come from the original's shadow maps.
  The occlusion pass draws a character in the form TEXELS (`shadow/occlusion.frag`), which computes the share for the
  texel of each pixel, and the surface reads its own pixel of that target. A read at the middle of the texel on the
  screen shows another thing where a sleeve or teeth hide the middle. The pass reads the maps for the characters and the
  sets with the shipped light alone (`readsOcclusion`), and its filters end early everywhere else. The shadow of a
  character on itself has the levels and the share of `shadow.skin_levels` and `shadow.skin`, as in S2, that of a tree or
  a house is whole. `relight.faces_shade` is the factor of the sky's light on them, 0 as a rule. A free fight shows them
  from sides for which the game placed no light. `relight.faces` is the share of the sun on them and
  `relight.faces_tint` turns the rig's light to the sun's hue on its side and to the sky's on the other.
- **Metals** show the brightest light around them as white light. Gold in a hall would else be brown. The original gives
  its blocks of metal and gems a small texture of a room (`env_environmentMap*`), whose few texels cover a block with
  torn patches. The look mirrors a room of its own in its place (`sunlitRoom` in `bodies/sunlit.glsl`), with a dark
  floor and a bright line at the height of the eye, in one direction for a texel. It is as strong as that texture or as
  the light at the place. The scene on the screen takes its place where a ray meets it, also on a door without a light
  map. The see-through front of a block of diamond or emerald is a pane with the same room.
- **Values.** The table's values are whole numbers in members of MaterialParams that the shipped programs leave out
  (`SunlitMembers`). The colour goes back to display values, as the blended sets and the grading of S1 need them.

`mods/vibrant` is such a mod, off by default ([design](../superpowers/specs/2026-12-22-vibrant-visuals-design.md)). Its
rows are in the Graphics tab. `mods/vibrant/look/materials.yml` gives the values per base texture by patterns of its
name. Its `emissive` decides what blooms, together with the glow of the game's own data. A mood, a file of
`mods/vibrant/look/moods/`, holds the lights, the shadow's style, the air, the water, the bloom, the exposure and the
grading. `mods/vibrant/look/scenes.yml` names the mood of each scene and changes single values. The player reads the
files again when an option of the look changes.

F4 opens the look's editor beside the running game while the developer options are on. It goes from the whole to the
single value: a mood, the sun's place on a pad, a few sliders for each topic such as Shade, Fog or Lamps, and under
Fine Tune the values behind them. A slider of the first level multiplies several values (`QuickScale` in
`look_topics.dart`), where 100 % is what the files have. A value that was tuned alone keeps its distance to the others.
The changes go to the shot on the screen, to its scene or to its whole mood and reach the frames within about 60 ms.
Another mood takes the place of the scene's own values too, but for those of its place such as the side of the sun
(`LookLayers.placeKeys`). The `relight.toward` of a mood gives the height of the sun alone where the scene has a shadow
light: the sun stands on the side of that light, from which the baked light comes too
(`BakedSceneLight.sideOfScene`). The pad for the sun in the editor does not know that side and shows the one of the
mood until the sun is moved. They are saved in
`vibrant/edits.yml` in the player's data folder, whose maps `scenes` and `moods` cover the look's files (`LookLayers`),
and stay for the next start. They have the form of the look's own files, so a finished mood can be copied from there into
`mods/vibrant/look`. The editor is a tool of the mod's part beside the game: `LookTool` in
`mods/vibrant/program/lib/src/editor/` gives its fields as data (`ToolPanel` of `lectern_mod`), and Lectern draws them
(`apps/mcsm_player/lib/src/app/mods/tools/`). `look_fields.dart` lists its values with their ranges, and a test finds a
value of the look that no topic has. Before the first change in a data folder the edits are copied to
`edits.before-program.yml`.

**The way through the game.** The row above the fields goes from scene to scene and from cut to cut (`jump_row.dart`,
`UiToolHost.jumps`, `realtime/look_jumps.dart` in the player). The keys work while the editor is open and no field has
the keyboard. They are the three keys at the right end of the bottom row by their place, `,` `.` `/` on an English
keyboard, since a laptop can lack Page Up and Page Down.

- Shift with `,` or `.` starts the episode at the last or the next scene, as Page Up and Page Down do. A press on the
  scene's name lists them all. They are the points of the episode's shipped debug menu, thus a scene can have several,
  such as `Skyland TD - Aiden Fight`. An episode without that menu has no list.
- `.` runs the game ahead to the next cut without drawing it (`next:cut` of the [player](player.md)'s fast-forward), `/`
  by 10 seconds and Shift with `/` by a minute. A held game shows the frame there and stays held.
- Such a run presses the first answer of a choice in the game's own menu, so the recording and the save have it too
  (`FastForwardTarget.skim`, `takeFirstAnswer`). It ends at a choice whose menu does not come up within 5 seconds, and
  one to a cut also in free play.
- The voices stop with the key. After a run the music goes on, and a line that is being said there stays silent. A line
  that starts in the first 0.8 s waits for them to pass, so key after key plays no line (`AudioBridge.leave`, `arrive`).
- `,` starts the run again along its own recording up to the cut before the shot on the screen. That takes the start of
  an episode and the run's length at the speed of the fast-forward.
- A jump back by `,` stays in the playthrough. The replay writes nothing, then the save slot goes back to that moment
  and the run saves in it again ([runtime](runtime.md) "Saves and choices across episodes").
- A scene started by these keys plays in the slot of the test run, `saveslot0.bundle`, and not in the playthrough's. The
  menu lists it as Test Run. Each such start uses it again. The slot begins with the choices of the run before it up to
  the last start of that scene, and its saves go. The next episode after the end of a test run plays in its slot too.

**Times.** A mood is a place, and the `time` of its file is the time of day for which its values were made. A scene, a
shot or an edit can name another `time` beside the mood, `morning` (6:30), `day` (12:00), `evening` (18:30), `night`
(0:00) or an hour such as `17.25`. `LookTimes` makes the light, the sky and the air of that time from the mood's values
by factors and blends them between the four. The light is the same from 9:00 to 16:00 and from 21:00 to 4:30. The sun's
height follows the hour all day on the side that the scene gives it. Around 5:12 and 19:48 the sun and the moon change
places close to the horizon with little light. A scene without a `time` keeps the sun of its mood or its own one.

The section `times` of a mood has what a time needs besides. Edits of the whole mood at a time with another light than
its own stand under `pale_garden/night` or `pale_garden/17.25`. They hold at that time and fade towards the next edit of
the same value, the mood's own time or the next of the four times (`LookTimes.framesAt`). The values that a scene has
for its own time fade the same way. A cave, the Nether and the End have no `time`.

**Shots.** A cutscene moves one camera from place to place within a scene, thus a shot has no name in the game. The entry
`adv_theEnd/2` in `scenes.yml` or in the edits is a shot of `adv_theEnd`. Its `camera`, `at` and `toward` are the agent,
the place and the direction to which the camera cuts, and the rest covers the scene's values until the next cut.
`FrameLookPasses.beforeFrame` gets the game's camera, also under a free one, before a frame reads the surfaces.
`ShotWatch` finds the cuts and `LookShots.find` the entry that starts within 3 metres and 15 degrees. The editor follows
the cuts by the same rule.

**Cases.** An entry with `while` in the place of a camera holds for all shots of its scene while an agent with one of
those names is visible (`LookShots.caseOf`). `adv_ellieCourtyard/storm` thus darkens Redstonia when the Wither Storm
comes. With `within: [x0, z0, x1, z1]` a case holds while the camera stands on that ground, as in a scene with a room
and a yard. The look tests both at each cut, so that no shot changes its light. With `fight: true` a case holds while a
fight of the mod Free Combat runs, which the property `Free Combat` of the camera's agent tells. There the player turns
the camera to places that no shot of the game shows. A shot with an entry of its own wins. The editor shows a case as
the shot on the screen. The look runs in the build isolate, thus the frame's plan carries the entry that the look used
(`FrameLookPasses.entry`, `BuiltPlan.lookEntry`) to the window's isolate. A case with `like` has the mood and the
values of another scene. The previews of the next episode show several places in one scene, each a group of agents, and
`adv_nextTimeOnMC101/nether: {while: [group_nether], like: adv_theNetherTransition}` gives each its own light.

Some scenes come back later in the story. Ep205 plays its last chapters in the town and in the office of the Admin's
time. The scene's own script swaps the lava of the moat for water by then, so `adv_beaconTownTwisted/free` holds while
`Group_water` is visible. `adv_towerOfficeTwisted/free` holds while the pickaxe of the last act is in the room. In Ep201
`adv_seaTempleInteriorCenter/dry` holds until the ceiling comes down, as the mist behind the giant would fill the wide
shots of the hall before.

**Programs of the surfaces.** A GPU works on more pixels at once the fewer registers a program takes. `materialRow`
reads a row of the material where a stage needs it (`bodies/four_lights_params.glsl`), as a copy of all rows at the
start doubled the registers of `mesh_sunlit`. The driver of NVIDIA gives the number through
`VK_KHR_pipeline_executable_properties`. On a Mac `bodies/half.glsl` makes `half1` to `half4` types of 16 bits, and the
other GPUs take them as 32 bits. Colours, normals and shares have these types, while places, depths and texture
coordinates keep all bits. The compute pipeline of the same code tells how many threads a GPU of Apple gives a program
(`maxTotalThreadsPerThreadgroup`). 384 is the least, and the surfaces are there. `mesh_sunlit` reads what the place
alone decides before it makes its material, such as the contact shadow, the bounce light and the lightmap. The same
order made `mesh_lit` slower on the M2 Pro.

**Presets.** The row Quality of the settings sets the options that cost time (`vibrant_presets.dart`). A mix that no
preset has reads Custom. A preset gives the lines that the 3D scenes have at about the most, from which it takes the
nearest step of Render Scale for the screen. The table has the scale for a screen of 2160 lines and the frames a second
there on an RTX 4060 Ti at 120 Hz, as the mean of four seconds with the look's bounce light still at work: Beacon Town,
the Nether station, Redstonia. With the look off they have 112, 119 and 120. The seconds of the attack on Redstonia with
the whole crowd in view have 105 at High and 113 with the look off.

| Preset | Lines | Scale | Light Shafts | Block Lights | Reflections | Bounce Light | Contact Shadows | Frames a second |
|---|---|---|---|---|---|---|---|---|
| Low | 1080 | 50 % | off | medium | off | off | off | 112, 119, 120 |
| Medium | 1440 | 67 % | medium | medium | off | medium | on | 113, 119, 120 |
| High, the default | 1800 | 85 % | medium | medium | medium | medium | on | 102, 118, 117 |
| Ultra | all | 100 % | high | high | high | high | on | 83, 97, 85 |

Without any of these options set the scale is 100 %, which reads High too. On the M2 Pro's own screen of 3024 by 1964 at
120 Hz, with the power adapter, Low has 118 frames a second in the Nether station and 116 in Beacon Town, Medium 80 and
61, High 64 and 50, Ultra 44 and 36. All options at high with a scale of 50 % have 116 and 81 there. On battery that GPU
runs at its middle clock. A player who turns the look on for the first time on a Mac thus starts with Low.

The passes at 3840 by 2160 are these.

| Pass | Size | Format | Work |
|---|---|---|---|
| `cascadeDepth` | 1024 by 1024 for each cascade | R32_FLOAT | Compute, one depth sample |
| `cascadeMoments C<n>` | the same, a layer of the shadow atlas | R16G16B16A16_UNORM | Two depth samples as moments, in the place of the shipped blur. A character's shade of one value per texel and the air read them |
| `look.giSides<n>`, `look.giSidesCopy<n>` | 16,384 sides, at high 32,768, in four textures of 2048 a row | R16G16B16A16_FLOAT | 16 rays a side through the cells, at high 24, and the lamps, only until the bounce light has settled |
| `look.giTrace<n>` | 128 rays and 2 texels per lamp by 256 probes | R16G16B16A16_FLOAT | The rays of the probes, as above |
| `look.giBlend<n>`, `look.giCopy<n>` | 8 by 8 and 16 by 16 texels per probe, up to 8,192 probes | R16G16B16A16_FLOAT, twice | The rays blended into the probes |
| `key_shadow` | 2048 by 2048 in a relit scene with a character near the camera | R32_FLOAT with a D32 depth | The characters and what moves |
| `view_occlusion_depth` | half the view with 4 mips in a window of 1500 lines or more, else none | R32_FLOAT | One sample of the linear depth, then of the mip before. The far steps of the next pass read the mips, which halves its time in close shots |
| `view_occlusion_raw`, `view_occlusion` (`hbao` with a light list) | half the view in such a window, else all of it | R8G8B8A8_UNORM, twice | 21 reads of the depth, then a mean of 16 |
| `look.glassShadow` | 4096 by 1024 in a scene with see-through glass | R16G16B16A16_UNORM with a D16 depth | The glass once per cascade |
| `sun_near`, `sun_moves` | 2048 by 2048, two layers, in a relit scene | R32_FLOAT with a D32 depth | What stands still around the camera, only when that or the step of the map changes, and what moves |
| `sun_far` | 2048 by 2048 in a relit scene | R32_FLOAT with a D32 depth | What stands still in the set, only when that or the step of the map changes |
| `sun_glass` | 2048 by 2048 in a relit scene | R16G16B16A16_FLOAT with a D32 depth | The panes once in the place of the sun's near map, only when one of them or that place changes |
| `over_behind`, `over_ground` | 3840 by 2160, the first with 5 mips | R11G11B10_FLOAT, R32_FLOAT | Copies of a relit scene that shows water, glass or a smooth set |
| `over_panes` | 3840 by 2160 in a relit scene with glass | R32_FLOAT with a D32 depth | The panes once |
| `main_over` | 3840 by 2160 | R16G16B16A16_FLOAT | Its water, glass, reflections, blended sets and particles, up to 24 steps a pixel for a ray, at high 48 |
| `look.fogReach`, `look.fogReachWide` | one texel a column of the grid | R32_FLOAT, twice | The farthest depth that the view shows in a column, then the farthest of nine columns |
| `look.fogInjectA`, `look.fogInjectB` | 160 by 90 by 64, at high 240 by 135 by 96, less for a view under 1920 pixels wide | R16G16B16A16_FLOAT, 3D | The light that each froxel scatters up to two slices behind what its column shows, two samples of the sun's maps, eight with `fog.cells`, and the local lights of its cell. Three times the samples without a history. Each froxel looks at another place in each frame and the history fades over a fifth of a second, against beams whose edges jump with the camera |
| `look.fogIntegrateA`, `look.fogIntegrateB` | the same | R16G16B16A16_FLOAT, 3D | The sum from near to far, as deep as the column shows |
| `look.air` | 3840 by 2160 | the scene's colour, R11G11B10_FLOAT, or `look.light`, R16G16B16A16_FLOAT, in a relit scene | The haze of the distance and the air. One depth and one sample of the sum, blended over the scene, with one sample of the scene in a relit one |
| `lookBehind` | 3840 by 2160 | R11G11B10_FLOAT | One sample of the scene, only in a frame with water or see-through glass |
| `look.panes` | 960 by 540, at high 1920 by 1080 | R16G16B16A16_FLOAT with a D32 depth | The water and the panes |
| `look.rays` | the same | R16G16B16A16_FLOAT | A ray per cell that mirrors, up to 32 steps, 24 on water, at high twice as many, and 5 halvings |
| `lookTrace` | the same, two targets | R16G16B16A16_FLOAT | 49 rays around each cell |
| `lookMirror 0` to `4` | 1920 by 1080 down to 120 by 67 | R11G11B10_FLOAT | One sample of the scene, then of the mip before |
| `look.marks` | 960 by 540, at high 1920 by 1080 | R8_UNORM | Four gathers of the glow target |
| `look.weather` | 3840 by 2160 | the scene's colour | Only with a section `weather`. Up to 4,000 particles as instances, of which a camera sees a few hundred, with one depth sample a pixel |
| `look.bloomDown0` | 1920 by 1080 | R11G11B10_FLOAT | The glowing pixels and the highlights, 4 samples of each input |
| `look.weatherGlow` | 1920 by 1080, over `look.bloomDown0` | R11G11B10_FLOAT | Only with embers, which are added to the bloom |
| `look.bloomDown1` to `5` | 960 by 540 down to 60 by 33 | R11G11B10_FLOAT | 13 samples |
| `look.bloomUp4` to `0` | 120 by 67 up to 1920 by 1080 | R11G11B10_FLOAT | 9 samples, added |
| `look.bloomCells` | 240 by 135 | R11G11B10_FLOAT | 16 samples, the mean of the bloom behind a square of `bloom.cells` down the height, which `compose` reads without a blend |
| `look.exposureHistogram` | every fourth pixel in each direction | buffer of 256 counts | Compute |
| `look.exposureAdapt` | 1 by 1 | R32_FLOAT | Compute |
| `look.compose` in `hdrLook` | 3840 by 2160 | R11G11B10_FLOAT | Bloom and exposure |
| `look_scene`, `post_color` | 3840 by 2160 | R16G16B16A16_FLOAT, then R8G8B8A8_UNORM, in S1 | Bloom and exposure, then the grading with the composite of the depth of field in the same draw |

The bloom and the compose replace the glow, which is eight passes with a composite at full size in S2.

The sky of a mood is drawn by the scene's own meshes with programs of the look (`SurfaceLook.skyOf`, `sky_paint.dart`,
`bodies/look_sky.glsl`). `sky:` in `materials.yml` names the part that a texture stands for. A mood with `sky.share` 0
keeps the original sky, as places without an open one need it: the End, the Nether, the sea and the menus.

- **Dome.** A colour for each direction of the view, from the one above to the one at the horizon, with a warm band
  around the azimuth of the sun and the halo of the disc. A grain of one step of the target's format hides bands. S2's
  dome draws with `mesh/mesh_sky.frag`, S1's with `mesh/mesh_sky_display.frag` in display values. S1's layers over a dome
  are left out while the share is 1. The sets of blocks in a dome's mesh are listed as `<mesh>/<texture>`.
- **Light.** The light that a scene gives its own dome changes the painted sky too, against the light at the scene's
  opening (`SkyPaint.takeLight`). A nightfall, lightning and lights that go out thus work as in the original. S2's
  dome has a light group of its own (`builder/sky_light.dart`). S1's has one light for all sides, the sum of its ambient
  light, its lamps and the layers over it, as some scenes light it by lamps alone. A dome that has had no light since its
  scene opened keeps the original sky in the mood of a day (`lightless`), since the look cannot tell what lights it.
  A save opens a scene in its middle, at another light. A scene that changes its light thus has `sky.scene_light`, the
  brightness for which its sky was made. Captures count their first stop as the opening.
- **Clouds.** The meshes are boxes whose alpha ends at 0 at their top. The look draws them solid, with the brightness of
  a side by its own direction, which makes the thin bright edges from below. They write depth, thus near ones hide the
  others. S2's clouds have a surface of their own and draw with `mesh/mesh_sky_cloud.frag`. The map over the
  ground of the shipped surface stays (`cloudBlock`). It ends the clouds 480 to 700 metres away, and in
  `adv_beaconTownTwisted` it cuts a hole where the camera flies. Within 25 to 70 metres of the camera and from above a
  cloud of either season goes back to its shipped alpha, as a solid one would cover the frame (`skySolid`). A sun below about 35 degrees colours the undersides on its side of the sky.
- **Disc and stars.** S2's texels are read sharp. The disc's texture keeps its square alone, as the dome has the halo.
  `builder/sky_disc.dart` finds the disc by its agent: `obj_skydomeSoluna`, or `obj_sun…` and `obj_moon…` in S1. With
  `light.sun_height` the mesh of S2's disc stands where the moved key light comes from. The shadow maps look along the
  moved light too (`turnedRotation`). In a relit scene
  whose mood places the sun with `relight.toward` the dome draws the square there and the mesh is left out with its
  depth, which would keep the dome out of its place. A `disc` of `[0, 0, 0]` is a sky without one,
  as after sunset. The two moons of Ep106 are one mesh, whose middle is no moon. Its scenes have that `disc` and a
  `halo` of 0, by which each moon keeps the halo of its own texture. The haze leaves out the place of the disc from
  100 metres on, or from the 280 metres of the dome where the dome draws the disc.
- **One source.** The haze of things far away (`vibrant_sky.dart`, `bodies/air.glsl`) ends in the colour that the sky has behind
  them. The scene's own fog takes the hue of the horizon and keeps its brightness. The reflected sky and the light of a relit scene take the
  sky's hue and keep their brightness, and `sky.light` is the share of the hue in the shade and in the air. A scene of S1
  without `relight` turns into linear light for the haze alone.

The colours are linear light. On a sunny scene of S2 a value of 1 shows as about 0.8 of the display.

The fog of the look draws in S2 and in the relit scenes of S1. A scene of S1 without `relight` has none, as it has no
sun with maps. The scene's own height fog stays in the main pass with its colour and distance. The look adds the light
that the air scatters and hides what is behind it by the same air. Its passes run in `afterOpaque`. The sky's clouds and
painted backgrounds are drawn before it. The other blended draws follow in the pass `mainOver` and take the sum of the
froxels at their own depth in their own shading (`bodies/look_air.glsl`). These are the forms with the static AIR of
`mesh_lit` and of `particle/particle`. A blended material that keeps the shipped light draws with `mesh_lit` too, whose
constant SHIPPED runs the shading of `mesh_clustered`. A material with a custom surface keeps the program of its
episode's cook, which has no such form. The light goes on mostly in its direction after Henyey and Greenstein with a
factor of 0.75, the default of Minecraft. The air is nearly clear with the sun behind the camera and glows towards it.
The lobe levels off near the sun. Air in a shadow gets the ambient light alone, which gives the beams. The density falls
with the height above the lowest place of the camera in the scene. Lamps shine evenly and with the square of the
distance in the air. A spot light over the radius `largest_lamp` with a shadow map makes beams instead, such as the
light from the surface at the sea temple. `lamp_shafts` spreads the halo of a lamp further into the air (`lampFall`), so
that whatever stands before one of the lamps with a shadow cuts shafts. `smoke` lets the density drift in clouds. A
froxel keeps a share of the last frame at its place, which starts anew with `reset`. From the twelfth frame after a cut
on, the slices of the grid take turns: each frame lights every second one and the others carry their light on. A pixel
sees the sum of all slices, thus half of its air is new in every frame. The froxels are in two volumes that change
places, so nothing copies the history. The option Light Shafts sets the size of the grid or takes the passes out. The
player sets `Render - No Volumes` on a GPU that cannot write 3D textures of half floats, which takes them out as well.

The sum of a long way evens out what the shadows cut into the air, thus strong light alone gives an even veil. These
values of `fog` make beams of it.

- **Beams.** With `shafts` a lit place in the air is part of a beam where the air beside and above it is in shade, as
  below leaves or behind a window (`keyShare` in `bodies/fog_inject.glsl`). Each sample looks at two places up to 5
  metres away across the light. The lower side is left out, as the ground would make a beam of every meadow under a low
  sun. `shafts` is the strength of the light there and `even` the share that air in the open keeps, at 0 only the beams
  show. This belongs to the place and not to the view. A comparison with the air around it on the screen would change
  the beams with each turn of the camera and take the even light of the fog and its colour away. Light through waves has
  its beams in the open too.
- **Light alone.** `hides` is the share by which the air hides what is behind it. At 0 the air only adds light and dark
  places stay dark.
- **Steps.** `cells` is the width of the steps of a beam. The light must reach all four quarters of a cell, thus the
  small holes between leaves make no beam and few clear ones are left.
- **Place.** `start` keeps the air clear close to the camera, which leaves the faces in a close shot without a veil. The
  share `sky` takes over between two and four times `distance`. The dome of the Far Lands is near, thus the air covers
  its sky with a distance of 100 and leaves nearly all of it clear with 70.
- **Up to the horizon.** The grid ends at `distance`. With `far` the air goes on behind it (`airBehind` in
  `bodies/air.glsl`), as a factor of its density, with less of it by the height and the light from all sides, as nothing there has shadows or lamps
  in the grid. A line of sight along the ground has the most of it and one upwards little, thus mountains, painted
  backgrounds and the lowest part of the sky go into the fog and the sky above stays clear. With `far` at 0 the
  furthest things have the least air, as `sky` then takes the fog from all that is far away. Moods of a dimension with
  a sky of one colour, such as the End and the Nether, have it. Under an open sky `sky.haze` does this in the colours
  of the sky.
- **Glass.** A beam behind a pane takes its colour, deeper than on a surface (`airTint`). S2 reads the glass beside the
  cascades and S1 the one beside the sun's near map, which reaches 24 units around the camera. Farther panes in S1 leave
  the light white.
- **Source.** A beam needs a source that the frame shows, such as the sun behind leaves, a gap or a window. `clear` ends
  the light of the air at about 90 degrees from the sun, at 110 in rooms, thus a view away from the sun has no beams.
  `rays` is for water, whose waves are the source. A room takes the direction of the light that its scene has there.
- **Strength.** `sun` is the factor of all beams and `sun_tint` their colour as factors of the sun's. `rays` cuts the
  light into moving beams where nothing else does.

The light from all sides in the fog, `fog.ambient`, follows the light that the scene gives its sky by the share
`fog.flash`. The factor is the one of the painted sky (`SkyPaint.light`), thus a scene without a sky of the look has
none. Lightning is shorter than the history of the fog. The froxels of the last frames therefore gain the same light at
once (`lastRight.w` and the two after it in `bodies/fog_block.glsl`).

The section `weather` of a mood or of a scene puts particles into the air (`vibrant_weather.dart`,
`bodies/weather.glsl`). It is off by default, and a frame without it has no pass of it. `default.yml` explains the
values. Rain is in the scenes in which the game rains, snow in the snowy ones, embers and ash where something burns or
lava stands. Slow green embers are fireflies (`embers_rise`), and dust that falls faster is snow or petals
(`dust_fall`). Scenes in daylight have no floating pollen, as single light squares before a wood or a bright sky look
like a fault. `adv_theEnd` holds the whole opening of Episode 1, thus the particles of the End are in the case
`adv_theEnd/end`, which its sky switches on.

- **Particles.** `embers` rise, flicker and go out, `dust` drifts sideways and `rain` falls as streaks of texels. One
  instanced draw has all three. They are hard squares in whole steps of brightness. The wind of `wind_speed`,
  `wind_direction` and `gusts` carries them.
- **Place.** The vertex stage finds the place of a particle from its number and from the time that the scene has run.
  Nothing is simulated on the CPU. A held game holds the particles, and the same steps give the same frame. The world is
  filled with equal boxes of 20 to 28 metres, and the draw shows the one in front of the camera. A particle thus keeps
  its place in the world as the camera moves or cuts. The ones closer than 1.5 metres are left out. From there to 7.5
  metres they get more frequent.
- **Frame.** The draw runs in `beforePost`, after the blended surfaces and the game's own particles and before the
  bloom. The pixel stage compares the depth of the scene itself, as the two frames have opposite depths. The vertex
  stage lays the scene's own fog and the look's air at the particle's depth over it. A second draw adds the embers to
  the first level of the bloom by `bloom.glow`. A frame of display values without the look's light gets display values.
- **Light.** The colours are linear light. That of dust and rain follows the light of the sky by `fog.flash`, as the
  fog does. Lamps and shadows do not change it.

The bounce light of the look (`Vibrant - Bounce Light`, medium by default) lights a scene in the place of Enlighten and
the scene's ambient colours, in the moods whose section `bounce` turns it `on`. A character with a rig in S2 keeps the
ambient light of the scene, as the rig is made for it and the walls would tint the skin (`litEffect`). The lightmaps
stay, as they have the lamps that are baked into them.

- **Cells** (`bounce_grid.dart`, `bounce_volume.dart`). An isolate of the look (`bounce_loader.dart`) takes them from their
  file or cuts them. Lectern reads the converted meshes and textures of the sets that the scene draws for it
  (`readSceneGeometry`, `packages/mcsm_look/lib/src/render/program/scene_files.dart`), as the archives and the textures
  need native code, which a mod's program cannot bring. It cuts a part of the scene into at most ten million cells of a half, one
  or two blocks that line up with the blocks. The part is the box of the scene in `bounce_boxes.g.dart`, which holds
  what its cameras see. `packages/mcsm_game/tool/bounce_boxes.dart` measures it along the first minute of each scene of
  the debug menu. A scene has half-unit cells where a box of them loses at most 5 % of the seen surfaces, or 1 % when
  the part around its agents is too large for them. The rest takes one unit and four scenes are fixed in the tool, among
  them Beacon Town with half a unit. On average 3 % of the view is outside of the boxes. A scene without a box there
  takes the part around the places that its file gives its agents (`scenePlaces`, `playedBox`), as wide as the cells
  allow. The places of a running game would give other cells at each start. The light ends within eight units inside of
  a face of the box that cuts the scene (`bounceAt`), since a wall behind it has no light at all. A cell just inside of
  a surface has its colour. A cell in which a small thing stands alone, such as a button, a torch or a post, stays
  empty, else the wall behind it would lose its light and its neighbours would get the contact of a whole block
  (`_isThin`). Each of its sides towards the open has a number. Grass and flowers have no cells. Glass lets rays through
  and tints them. A long and thin triangle has as many rows across it as its length needs and as few places in each as
  its width needs. Ten million cells take half a second to two seconds on an M2 Pro. The cut scene is kept in the
  player's data folder, `cache/bounce/cells-<version>` (`bounce_store.dart` over `KeptFiles` of `mcsm_paths`), up to 1 GB, which has room for the scenes
  of both seasons. The file's name changes with the meshes, the materials, the box and the scene file. A disk with less
  than 5 GB free gets no file. The listing of a scene reads it ahead of the first frame in S2, once the game has opened
  the scene and placed its agents. The cut runs at the first visit alone and the tests run it on the JIT, thus a
  change to it needs a start of every scene in a release build without these files. The release compiler reads a field
  ahead of a loop when only a variable with the test for null guards it (`_markRow`), and the player ends without an
  error.
- **Sides** (`gi_sides.comp`). Each open side sends 16 rays over its half of the space in an update. A ray takes the
  light that leaves the side it meets, thus every round adds a bounce, or that of the sky. The sun and the lamps light
  the sides with shadows from the cells, those out of the view too, as light that follows the camera would change with
  each cut. The part of the light from the lamps that the lightmaps hold is kept beside the whole. A surface with a
  lightmap subtracts it. After the first four rounds the sides take turns with the probes, a frame each. Only numbers
  are kept (`soundLight`), and a ray takes nothing from a side that has no light so far (`sideWritten`). One value that
  is no number would spread from side to side through the whole scene within half a second and stay.
- **Probes** (`gi_trace.comp`, prismarine_gi's `gi_blend_main.glsl`) in the open between the cells light characters and
  what else has no cell. They stand in the part around the agents alone, as over a whole town they would be too far
  apart for a face. Their rays take the light of the sides.
- **Surfaces.** The static BOUNCE of `mesh_lit`, `mesh_water` and `mesh_sunlit` reads the four sides around the pixel in
  its plane (`bodies/look_sides.glsl`), else the probes. The builder binds the textures from `SurfaceLight.bounce` and
  `BakedSceneLight.around`. A scene of such a mood has these programs from its first frame on. The block `Probes`
  (`BounceLight.role`) has the numbers of the mood for each frame.
- **Shade in the open.** The ground in the sun would turn all shade to its own colour. A side also keeps how much of the
  open it sees, which is the sky and ground more than two to eight metres away that lies in the open itself. By that
  share, times `sky`, its light takes the hue of the mood's `light.ambient` and half of the painted sky's. The lamps of a
  lightmap take the hue of `light.ambient` by the same share. Close blocks still show their colour in the shade.
- **Relit scenes of S1.** The new sun, the sky of `relight` and the glowing blocks light the cells. Their light stands for
  the colours of the baked maps in the shade. The baked light of lamps that glow nowhere stays by 0.6, and places that
  the artists kept dark stay darker.
- **Settling.** The first frame of a scene whose cells are there makes up to 48 updates of 16,384 sides, enough for
  two rounds, and shows the light at once. Else the scene keeps its own light until two rounds are done, and the new
  one fades in over `fade` seconds or with the next cut. Six updates run in each frame for the first four rounds, then
  one in each frame. The passes rest after 16 rounds and at least 240 updates, at the latest after 40 rounds
  (`roundsOf`). At high these are 26, 384 and 64, the same share of its rounds, with updates of twice the sides. A
  small scene thus keeps its many rounds, which cost little there. Between 16 and 80 rounds the frames of five scenes
  differ by 0.3 of 255 levels or less in the mean. A lamp or a sky that changes by a twenty-fifth starts the passes
  again from round 4, or an earlier one for a larger change, so that nearly no old light stays (`roundAfter`). The
  probes follow the same rounds. A flicker is followed over 1.5 seconds.
- **Values.** `look/bounce.yml` has the defaults, then come the mood's section `bounce` and the scene's own values. The sun
  and the lamps are those of the mood, and the painted sky gives its hues. `mood` is the share by which the light takes
  the hue of the mood's `light.ambient`.
- **Views.** `view: 1` shows the probes and `view: 2` the cells by the light of their sides, in scenes of both seasons.

The moods of the scenes follow the share of the air within 40
metres of the camera that the key light reaches, measured along the recorded routes of Ep201. Its median is 0.94 in
Beacon Town, 0.81 in the rival town, 0.71 in the alley, 0.58 and 0.42 in the treasure room by day and at night and 0.27
in the rival town's treasure room. A room with a small share shows beams with a low strength. The scenes of Ep202 to
Ep205 have their moods by their lights and names and were not measured.

The grading of a mood (`LookGrade`, `packages/mcsm_look/lib/src/post/look_grade.dart`) takes the place of the scene's
tone curves and vignette by its `share`. The program `post_color.frag` works it out from the ungraded colour. It keeps
the brightness that the shipped grading gives a middle grey. It bends bright light towards white, mostly per channel, so
that a hot orange turns yellow and not pink. The shipped levels stay, since scenes fade with
them. The values lie in floats of the `FramePost` block that are zero without a look.

The pipeline states of the look are made ahead of play, since a driver takes 150 to 300 ms for a new one of `mesh_lit`.
`mods/vibrant/look/states.json` lists those that only the look draws with, by scene and by the options that choose
programs (`PipelineStateList`, `packages/mcsm_look/lib/src/render/pipeline_states.dart`). A state is the programs with
their constants, the vertex buffers, the blends, the depth, the cull and the formats of the targets.

- **Making.** `LookStates` (`packages/mcsm_look_scene/lib/src/render/look_states.dart`) asks the engine for the states
  every 8 ms, 8 at a time in the menu and 2 in play. The threads of the engine make them (`StateMaker`, engine patch
  0056). On an engine without that patch nothing is made ahead. The warm-up of a scene asks for its states the same way.
- **Start.** The mod's part beside the game gives its wish (`VibrantPlayer.pipelineStates`): the list, the options that
  are off and the reflections. `ModStates` in the player starts the work with the look on, as it is switched on and as an
  option of it changes. A state that the driver still has in its cache is ready at once. An update of the
  player, the driver or the engine therefore needs no mark of its own.
- **Order.** A predicted scene goes first. The switch to a scene waits up to 6 s for the states of that scene and the
  UI thread goes on meanwhile.
- **Progress.** `LookStates.progress` has the count of the states made and of all once the work has taken a second. The
  description of the row Vibrant Visuals in the Graphics tab shows it.
- **The list.** `mcsm_game`'s `tool/pipeline_states.dart` lists the states without a GPU. Run it again after a change of
  the look's programs, of `materials.yml`, of the moods or of the game folder's meshes. A state that the list lacks is
  made by the warm-up. `vibrant_states_test` fails for a program that is gone.

A listing of a scene ahead of its open takes the light and the sky of that scene (`listedSurfaces`), which choose its
programs, while another scene shows.

#### A look as a program

A mod that is a program of its own can give the look
([design](../superpowers/specs/2026-12-30-compiled-mods-design.md)). Its part `Look`
(`packages/lectern_mod/lib/look.dart`) stands behind a `ProgramLook`, which is registered as any other `FrameLook`
(`packages/mcsm_look/lib/src/render/program/`). Vibrant Visuals is such a program, `mods/vibrant/program`. The tools
and tests make its look from the constructor in their own isolate (`mcsm_vibrant_mod`). Lectern has none of its code. In
a debug build, which starts no programs, the game keeps its original look
([plan](../superpowers/specs/2026-12-30-vibrant-as-a-program.md)).

- **Calls.** Lectern calls the part at the hooks of `FrameLookPasses`, up to six times a frame, and once for the light,
  the baked light or the sky of a scene. Each call for passes has the facts of the frame in its input: the camera, the
  light with its lamps, the sky and a bit for each texture of the frame (`LookFacts`).
- **Passes.** The mod's `SceneFrame` has the methods of `LookInputs`. Each writes an order. `LookOrders` carries them out
  on the `LookInputs` of the frame after the call. Texts, textures and storages get a number by an order at their first
  use. A `LookPass` keeps the maps of a pass while its order stays the same. A stage that Lectern lacks costs the passes
  with it and gives a warning.
- **Values.** The surfaces are a table of patterns with values (`SurfaceTable`), which Lectern matches itself. Each
  answer has the versions of the surfaces, their table and the grading. Lectern asks for the values when a version
  changes. One function lists the values of a class for both ways (`look_values.dart`).
- **Requests.** The visible agents, the meshes of the scene with the sizes of their files and the folder, once per cut
  or scene. `readGeometry` lets an isolate of Lectern read meshes with small textures. It gives them as plain data
  (`SceneGeometry`) to a `NativeMail`, a place in memory where any isolate of the mod can wait for them.
- **The start and the end.** Each session gives its build isolate the running mods (`RunningMod`), which makes their
  looks there and leaves them as it closes. A look whose program has ended, before or during a session, leaves the scene
  as it is. An access to the memory of an ended part throws.
- **The limit.** A call that takes longer than 250 ms ends the mod. A run that draws into files has no limit.
- **A throw.** The passes of the call are left out. Numbers that it gave stay, as both sides count them. Without a last
  pass of the mod the scene is copied as it is. The tenth throw ends the look of that builder.
- **The cost.** 25 passes with 8 blocks of 1,280 bytes take 16 µs more than the same ones inside Lectern, as machine
  code on an Apple M2 Pro. The part ran without a program, whose five calls take 1.3 to 2 µs each.
- **The check.** `program_look_test.dart` has a small look with a pass of each kind in both forms and compares their
  plans.

## How to check it

- The D1 reference (`dart apps/mcsm_player/tool/d1_check.dart compare`) must stay byte-identical unless a change means
  to move it ([testing](testing.md)).
- For heavier changes, capture the corpus routes' frames and compare them frame for frame against the last good
  build's.
- Visual fixes are verified in real time with recorded frames (F6, `--record-frames`) and a side-by-side against the
  Wine oracle at the reported moment; oracle frames need the idle phases aligned first ([oracle](oracle.md)).
- `mcsm_game`'s `tool/route_plan.dart` writes one frame's plan headless; the player replays it (`--plan-replay`) and
  dumps every target and `MCSM_GPU_PASS_LOG` times passes. Its options:
  - `--build-from=<t> [--codec]` builds a stretch of frames as the player's build isolate does and prints their CPU
    time; with `--out` it writes the last one's plan and with `--forget` it lets go of a closed scene's agents as the
    player's plan maker does; `--build-from=0` then builds the player's state from a route's start, kept draws and
    skinning places included;
  - `--programs=<file>` with `--rows` writes the programs that the frames' draws take in the player's runner, the
    cooked forms of the pulled passes by the runner's choice made from the cooked folder (`CookedChoice`: an
    episode's library form by its `.pulled` form, a program of the app by its form with `PULLED` at 1), in the form
    of `MCSM_FRAME_LOG_PROGRAMS` ([player](player.md)). Its `lit` counts the draws whose vertex stage reads the
    lightmap or Enlighten coordinates (TEXCOORD4, TEXCOORD5), drawn pulled or by record with the reason; with
    `--build-from=0` it covers every frame of a route;
  - `--scene=<set>:<script> --command=<the button's Lua>` enters a debug start;
  - `--lua=<t>:<code>` reaches a moment no route leads to, such as a chore started on its own, as the oracle's `lua`
    does on the exe's side;
  - `--cursor` draws the game's cursor at cursor 0, which `--lua=<t>:CursorSetPos(Vector(x, y, 0))` moves.
- `mcsm_game`'s `tool/look_plans.dart <overlay>...` checks a change of a look that must not change its frames. It starts
  the scenes of the debug menu without a GPU and prints a digest of the whole plan of some frames: every pass with its
  programs, targets, bindings and bytes. The frames wait for the cells of the bounce light (`vibrantWaitKey`). Two
  runs give the same lines. `--write=<dir>` writes the plans as text for `diff`. `--program=<library>` takes the look from the
  mod's compiled program, which `tool/mod_program.dart` makes. The tool then has to be compiled itself.
- The refusal census counts the draws that no effect draws. `tool/refusal_census.dart <overlay>...` (`sceneRefusals`)
  lists every scene of an S2 overlay whole as the slice gives it, hidden agents and the UI scenes included, through
  the player's warm-up, and exits 1 on a refused draw. A scene whose agents come only from its `.fscene`, such as the
  treasure room's main scene, lists none there. `route_plan --refusals=<file>` counts the refused draws of the built
  frames along a route and of each scene's whole listing when it first becomes active, the agents that its Lua made
  included. `refusals_data_test` fails on a refused draw of the treasure room's scenes and of Ep201's Beacontown
  and UI scenes.
- `research/2026-12-04/material_reader/compare.dart <slice>` compares, for every material of a slice, the switches
  that the S2 builder takes from the glTF description with the compiled record's and the chain's;
  `write_overlay.dart` writes the glTF materials of a game folder's overlay into a folder that a mod overlay can apply
  over a copy of the game folder.
- A look: `route_plan --digests` without `Render - Look` equals the digests of the tree before a change, and
  `--render-pref="Render - Look=vibrant"` lists the look's passes. The tests are `frame_look_test`, `middle_grey_test`,
  `surface_look_test`, `lit_relief_test`, `water_effect_test`
  and those of `mods/vibrant/program/`, which compare each draw with the interface of its program.
- `MCSM_HDR_CAPTURE=1` captures in the extended range at a peak of paper white and `MCSM_HDR_CAPTURE=0` the range
  above paper white before the curve.

## Open items

- With the look on, a frame of Ep105's `adv_jungleFortressNight` costs 2.4 ms more on the CPU in Lectern's own builders,
  4.35 against 1.96 ms in the median, as machine code on an M2 Pro. The look's own code takes 0.02 ms of it. The cause is
  not looked for.
- A release has to build the compiled mods on a Mac with Xcode. Elsewhere their Metal shaders are source text, which
  macOS compiles when the mod loads.
- The environments of the scenes were seen in stills of the player on the RTX 4060 Ti at 1920 by 1080, up to six of each.
  Not seen for sure: the cases `adv_ellieInterior/storm`, `adv_sorenValleyDestroyed/storm`, `adv_wonderlandSpire/admin`,
  `adv_beaconTownTwisted/ashes`, `adv_terminalControlCenter/colossi` and `adv_creepyGraveyardTrap/fire`, the wool garden
  of `adv_theEndMansion` and `adv_prisonZombieMine`. S2's lamps were not seen in motion while a shadow of theirs fades.
- GPU time of the vibrant look at 3840 by 2160 on the RTX 4060 Ti with all options at high, as medians: 9.4 ms in the
  Nether station, 10.2 in Beacon Town and 11.5 in Redstonia, with the look off 5.0, 5.4 and 5.7. The main pass takes 3.6
  to 5.9 ms of it, the passes after it 2.5, the fog 0.6, the contact shadows with the depth ahead of them 0.4 to 0.8 and
  the bounce light 0.5 to 1.1 until it has settled. A lamp costs 0.06 ms where it reaches the whole view, half of it for
  the test of its distance, and its shadow next to nothing. Lighter math in that loop gained nothing. The nearest panes,
  the giants in the far map and the fog up to the horizon take 0.05 to 0.4 ms at the preset High, most of it in the
  attack on Redstonia.
- Known faults of the look: lava is more orange than the original's in `adv_magnusInterior`. The walls of
  `adv_sorenCourtyard` lack about four levels of violet, whatever the material, the lamps and the grading. The painted
  shadows of the wilderness run out over a block or more in places. In `adv_terminalControlCenter` a lava lamp lights
  the background in some runs and not in others, six seconds into the scene.
- On the first visit to a scene the bounce light needs its cells, which the isolate cuts in 0.4 to 1 second on the M2
  Pro. In Boom Town and in the treasure room the frames of a first and of a second visit there differ by at most 1 % in
  brightness from the third second on, while the scene still fades in. A slower machine or one under load shows the
  change later, by up to 17 % of a room's brightness. Not measured: Windows.
- The relit scenes of S1 were seen in the player on the RTX 4060 Ti at two moments each, 84 entries of the debug menus
  with water, glass, reflections and lamps. Not checked: the rest of each scene, motion outside of the treehouse and
  Boom Town, Metal, a camera under water, `adv_keyArt101` and the previews of the next episode.
  Glass colours the sunlight within the sun's near map alone, 24 units around the camera. The smoke has the light of the
  scene as a whole, not that of the lamps beside it.
- The panes behind others, the water of dark scenes and the room of the metals were seen in stills of the preview on
  Metal at 1920 by 1080, in the town fair, the temple hub by day and by night, Redstonia, Soren's hall and the Order's
  treasure room, and in the player with Vulkan at the first five of these places. Not checked: caves with water beside
  lamps, blocks of lapis and the panes of Season Two that lie behind others.
- The shadows of characters and the contact of the look were seen in stills of the preview on Metal at 1920 by 1080, in the
  treehouse, the town fair and its hall, the temple hub, Beacon Town and its alley. Not checked: the player, their GPU
  time at 3840 by 2160 on the RTX 4060 Ti, the order hall, the rival town's treasure room, a scene of display values
  without a shadow light, whose depth prepass is new, and a shot whose rig turns while the camera stays.
- The lamps that follow the story and the beams were seen in stills on Metal (`$MCSM_DATA/evidence/vibrant/colour/`): the
  amulet in Ep102's and Ep103's rooms and set down by hand on Ep204's road, the gold gauntlet of Ep205's terminal, the
  beacons of Ep104's pyramid and of Ep205's town, and a Nether portal. All shader forms compile for Vulkan. Not checked:
  the player, motion, the GPU time, the guardians, the prismarine soldiers and colossi, the magma golem, the respawn
  flash and the poisoned arrows, which have the halo of the amulet, and the portals of the jungle fortress and the
  portal hallway. A beam lights a wall behind another wall too, as it has no shadow. The air glows only near a beam's
  lower end.
- The light of a lamp takes no colour from stained glass. A map per lamp would need one more pass for each lamp with a
  shadow near a coloured pane, about 10 MB for four lamps with four faces of 256 texels, one more texture in all
  forms of `mesh_lit` and `mesh_water`, and one read per pixel and lamp. In Ep204's Xara Town 29 of 55 lamps are within
  three units of a coloured pane, in Ep205's terminal 18 of 450. In Ep201's Beacon Town it is 57 of 246 with most of the
  panes white, and in the treasure room and the rival town none. Three lamps of a frame have a shadow at medium, which
  are seldom these.
- The bounce light is on in the moods whose stills it made better. Not measured: its GPU time while it settles, above
  all the first frame of a scene with its 48 updates, and the cost of its reads in the main pass. The fade of three scenes
  had no jump in brightness, with and without the cut scenes in the cache. Outside of its cells
  a scene has its own light (`bounceAt`). A box that cuts the ceiling of a room lets the
  sky in, as in the large hall of `adv_rivalTownTreasureRoom`. Doors and other parts that move keep their cells where they stood when the scene opened.
  S1 has no listing ahead of a scene, thus its light always fades in. The light stays off in `lamp_room`, `storm_dusk`
  and `moon_night`, whose rooms and nights only got darker or did not change.
- The look's sky is set for the scenes whose mood has a `sky.share`. The others keep the original one: every scene of
  the End, the Nether and the sea, S2's prison and underground, whose dome `obj_skydomeCloudTile` is painted, the
  backgrounds of the menus, and most of S1. Not checked: an S1 scene whose clouds are seen from above.
- The first run of the vibrant look on the RTX 4060 Ti under Linux, with empty caches of the driver, had 33 gaps over
  100 ms in Beacon Town's first 45 s, 18.2 s in all, before the states were made ahead. Now it has 8 with 7.5 s, against 4
  with 4.8 s in the second run. The gaps that are left lie in the load of the scene, as with the look off, but for one
  of 0.17 s. The 311 states that both seasons had then took 19 s on the threads of the engine. Not checked: Metal, Windows and the
  switch of the look in the settings. Three causes of a stall stay. A draw of a state that no list has, such as a surface
  that fades, waits in its frame. The list leaves out the states whose vertex stage is from an episode's library, 51 of
  `mesh_lit` and `mesh_water` in S2, which the warm-up makes. The compute programs of the bounce light are made on the UI
  thread.
- The look needs 423 states of the app's programs in both seasons with every option at its default, 366 of them of
  `mesh_lit`, `mesh_sunlit` and `mesh_sky`. These have 145 pixel programs with their constants. The eight programs of
  `mesh_sunlit` have 16 states. A scene has up to 77 states, most of the heavy ones. The constant `ENV_KEY_LIGHT` alone
  makes 242 states of `mesh_lit` out of 168. A test of the key light's colour in the uniform block could take its place.
  Its cost on the GPU is not measured.
- CPU time of the vibrant look on the workstation of the RTX 4060 Ti: the build of a plan takes 3.1 ms in the destroyed
  fair and 3.5 ms in Redstonia, against 2.7 and 1.8 ms with the look off. The render thread records 1.3 and 2.3 ms
  there. With the crowd of the attack in view they take 5.7 and 4.8 ms. Beacon Town at Low, whose GPU time is 3 ms, thus
  has 112 frames a second. On the M2 Pro at 1512 by 850 with all options at high a frame of Beacon Town takes 11.9 ms,
  with the look off 6.1. The main pass takes 4.6 ms of it and its vertices 1.7, the sun's shadow maps 1.5, the fog 1.3,
  the rays of the reflections 1.0, the contact shadows and the copy of the frame for the window 0.3 each. Some of these
  run at the same time. Not measured: Windows, another GPU and a preset that the player picks by itself.
- The vibrant look's surfaces were seen in stills that a tool of its own drew from whole plans on Metal
  (`$MCSM_DATA/evidence/vibrant/materials2/` and `materials3/`, the square, the alley and the treasure room). Not
  checked: the blocky shadows of the lamps in the player, the pulled forms, Vulkan, motion, the GPU time and all of S1.
- The house atlases, a quarter of the area of Beacon Town's sets, are plain rough blocks. Each needs a mask texture of
  its own size with metalness, emissive, roughness and height in its channels.
- S1's lit surfaces are in the treehouse and at the town fair. The player drew the treehouse on Vulkan as the stills of
  the tool do, without more flicker than the shipped look in a clip of one second. Its lamps and the fair were seen in
  stills alone and Metal is unchecked. Its blended sets (clouds, water and particles) keep the shipped light.
  Reflections have no form for S1. Its bloom takes the glow of the game's own data alone. Baked sunlight on a place that
  the new sun does not reach counts as the light of a lamp too.
- S2's custom surfaces without a standard form keep the shipped light, by the table in "Looks of build-time mods". The
  enchanted swords are the largest gap among them. The cook would have to give the two surfaces names that differ.
- The standard forms of the custom surfaces were seen in stills of the preview on Metal at 1920 by 1080, in Beacon Town
  and the damaged one, the sea temple, Fred's town, the control center and the terminal montage
  (`$MCSM_DATA/evidence/vibrant/surfaces/`). Not checked: the player, the moment at which a character starts to glitch
  and changes its light, the prison golem, the ghast and the zombies, whose shots were not found, the ice of the
  terminal montage and the walls of Romeo's arena in the light. White is as blue as the shade that it is in, thus the
  white of an eye in Beacon Town is a light blue as the shirts are.
- Not checked in the vibrant look: S2's slime blocks, whose row in the table counts them as glass. The distant falls of
  `adv_skylandTownDestroyed` are fainter than in the original, where they are indigo.
- The reflections of the vibrant look know only what is on the screen. Water under a tree whose top is outside the
  frame mirrors the edge of the frame instead. Blended things, such as other water, panes and particles, are not in them.
  A thing that moves shows in opaque surfaces one frame late. A ray behind a thing near the camera, such as a character,
  is lost at half a metre behind its front. Bright specks of the lake's ground are left on water beside the upright edges
  of a quay. Before `mirror_smooth` came they took 0.1 ms of the frame at medium and 0.1 to 0.7 ms at high at 3840 by
  2160 on the RTX 4060 Ti. Not checked: the GPU time with `mirror_smooth` and moving cameras close to glass.
- The water of `adv_nextTimeOnMC201` and the opaque water of the sea temple's ocean and
  treasure room are standard materials and draw with `mesh_lit`. The depth under the water comes from the opaque scene,
  thus an object that is blended has no depth of its own in it. Not checked: the player, motion, the GPU time and the
  water of Ep202, Ep203 and Ep205.
- The fog of the vibrant look takes the shadows of the cascades alone. A room whose walls cast no shadow into them would
  show sunlight in its air, since the baked visibility of the key light is only on surfaces. Only the scenes of Ep201
  with a key light were looked at.
  Lights that no lamp explains, such as fill lights of a cutscene, also glow in the air.
- The weather of the vibrant look was looked at in frames of 96 scenes on Vulkan and in motion in
  `adv_skylandTownDestroyed`. Not seen with it: `adv_theNetherTrainTile`, which no script of its own opens. A debug
  entry with the name of a scene's script opens every other scene (`start` of a route). Rain falls under a roof too,
  thus a scene that starts in a room has none, such as `adv_creepyMansionGraveyard`. A particle behind a pane of glass
  or behind water is drawn over it, as these write no depth. The depth of field does not know the particles.
- The fog of the vibrant look: blended custom surfaces, such as beams of light and the armor of creepers, take no fog at
  their own depth, as the cook writes their programs. It needs a second set of library forms. Season One's blended draws
  take the air of the surface behind them. The fog stops growing at the end of its grid, 150 metres from the camera.
  Beams from openings narrower than about a froxel blur into the air around them.
- Texture packs, checked on Linux (`$MCSM_DATA/evidence/mods-packs/`): captures of Ep201's Treasure Room and of Ep101's
  opening with tinted packs show every texture of the pack. The same frames without a pack equal the build before. With
  489 textures of Ep201's Beacontown at twice their size, the walk there at 3840 by 2160 on an RTX 3090 held a median of
  8.35 ms between frames and 10.4 to 10.6 ms at the 90th percentile, against 8.34 and 10.7 ms without the pack, in two
  pairs of runs. The GPU memory was 4264 MB against 3192 MB. On the Windows
  tablet Ep204 drew 400 textures from a pack. Not checked: Metal, a GPU with 8 GB or less and a pack for a whole
  season.

- S1's texel edge reads: S2's programs, which sample without the texture table, and the S1 draws outside the
  pulled passes were not swept for coordinates that stay on a texel edge. The edge read was checked at the Town Fair
  and in D1 on the M2 Pro and the RTX 4060 Ti, not in other episodes or on Windows.
- The smooth shadow edges were checked at the Town Fair (the owner's frame at 1113.01 s and 692–708 s) and in D1 on the
  M2 Pro, not in the other episodes. At 3766 × 2061 the edge on Jesse's forehead goes from 13 to 17 pixels wide (10–90
  %) and the edge's deviation from a straight line from 1.8 to 0.4 pixels, at 1600 × 876 from 5 to 10 pixels and from
  0.75 to 0.19 (`$MCSM_DATA/evidence/shsmooth/`). Slanted faces that shadow themselves, such as the shirts at the Town
  Fair at 708 s, show soft diagonal stripes where the exe shows grain; a receiver-plane depth on the compares removed
  the stripes but also the head's shadow on Jesse's chest in D1's 60 s frame and is not in. The RTX 4060 Ti was
  checked on an earlier step of the filter, the kept-draws check and the validation layer not on the last one. An exe
  frame of this shot is not compared.
- The render scale of the Ep104 cottage basement's signs (`obj_signA` to `obj_signA04`, 0.86 × 0.58) has not been
  compared with the exe on a frame that shows their text; it follows Skyland Town's Inn sign.
- The S2 builder takes a draw's switches from the glTF description of its material and its values, texture inputs and
  pass CRCs from the compiled record and the chain, until the folded Mesh effect draws from the description (the one
  shader set design, "The reader"). The description's values functions, which carry the fields that agents override,
  run on the CPU into the standard block (`ValuesProgram` of `preshader.dart`, each GLSL step as the pre-shader
  interpreter's step of the same form), which the G-buffer's alpha form binds. An agent's value of a member goes
  through the member's entry of `conversions` first (`convertedParameter`). The vertex functions of the materials that
  move their vertices are in the description and the library forms draw them. A texture field gives the parts and
  runtime names of its UV transform only where its coordinates read the transform's six scalars as the exe writes
  them: 124 fields of Ep201's materials and 63 of the treasure room's. 524 and 276 materials there have a transform
  that an agent moves without such a field, none of them a material of the G-buffer's alpha form. A field whose
  coordinates a parameter with a runtime name feeds through a pre-shader is not computed. S1's GLBs carry `MCSM_material` from S1's material
  classification and S1 draws from `TtMaterial` until its effects move into the framework. Not checked: Ep202 to
  Ep205 and the female overlays after the materials migration.

- `mesh_clustered` rounds the clustered lights' sum in a few isolated pixels otherwise than the slice's Mesh program
  ([KD-look-mesh-clustered-light-rounding](../known-differences/KD-look-mesh-clustered-light-rounding.md)). Every
  episode's cook refuses one entry, a custom surface with a vertex function at a skinned key, whose vertex function
  reads the bind pose. A library form rounds a water or unlit surface otherwise than the slice's program
  ([KD-look-library-fast-math-order](../known-differences/KD-look-library-fast-math-order.md)). The full sweep of the
  five S2 episodes' shipped stages (the one shader set plan, E2) finds no other difference in mesh_clustered, the
  library forms and the folded effects. It has no side for the depth library forms and the vertex functions, which
  the plan replays compare only in frames. Vulkan has no harness. The main pass of `mesh_clustered` takes the GPU
  time of the merged programs on the Mac and the RTX and records no longer. Not checked: a library form at a skinned
  key with the vertex colour, the menu's beacon through `depth/linear_depth`, which no route of ours shows, the linear
  depth on Vulkan and the cloth of `3b25c5d2861d1b57` (Ep203, Ep204) in a frame after its sheen fix.

- Not drawn, with a warning logged: normal and environment maps, the exe's own FXAA for level 1 and the level-1 frame
  itself.
- Soft particles and Gobo Color have no S1 data to draw; toon outlines and the bridge's projectors are not yet seen on
  screen.
- The glow mask's MAX pass is compared with the exe only on Town Fair Hall's and Forest Chasm's captures, not in a
  real-time run and not on other scenes with glowing alpha-path sets.
- Particles: cross-bucket draw order, quad and rotation-3D geometry, sphere and cylinder spawn, affectors;
  point-sampled atlas mips.
- Text2: CJK breaks, image markup, Max Lines and Percent To Display paging.
- Real time: S1's slowest frames are measured in [perf](perf.md).
- The extended range against SDR (`$MCSM_DATA/evidence/hdr2/`): Ep201's opening (from
  `--start-at=scene:adv_orderHallTreasureRoom201`) is within one level on 98–100 % of the pixels and more than 4 levels
  apart on at most 0.2 %, where SMAA's edges blend values above 1. S1's treehouse is within one level on 96–100 %, but
  up to 150 levels brighter on up to 1 % in a band of a few pixels round the sky in the window, by the bleed above, so
  the spec's "within one level" does not hold there. S1's depth of field blurs its 8-bit layers, its FXAA (level 1)
  reads values above 1, a 3D view laid over S1's frame (`over`) is clamped and at a render scale under 100 % the
  upscale filters linear values in S2.
- The range above paper white before the curve: the treehouse 0.02–17 % of the pixels, the largest 1.1–24 (the sky in
  the window and the glow's halo); Ep201's opening 0–1.9 %, the largest 0.4–6.5; Ep204's recap at 8.7–11 s 1.2–17 %,
  the largest 1.4–4.9 (side-by-sides in `$MCSM_DATA/evidence/hdr2/sbs/`). Not yet captured: S1's Ep104 command-block
  flash, Beacon Town's sky, the S2 dump routes.
- Glowing particles in the extended range (`$MCSM_DATA/evidence/hdr3/`, peak 4): in Ep201's caves drive at 881 s
  (`look2/routes/hl1.jsonl`) the torch flame reaches 1.06 without the lift and 2.90 with 400 %, beside the torch
  head's 3.3. S1's treehouse torches reach the peak at their base without a lift; a lift of 400 % there filled the
  whole flame at the peak and lost its gradient. Not checked: the lift on a device, other glowing S2 effects in a
  capture (sparks, embers, the portal, lightning) and the two S2 effects whose colour passes the fill's byte,
  `fx_cubes` (Ep205's terminal control centre) and `fx_lightningStreaks` (Ep204's recap was identical with and without
  the wide colour).
- The End mansion's split screen (`cs_gatOuttaHere_1`, 7.10–7.77 s) tints the frame blue where GameApp.exe's darkens
  it: the port's RenderTexture holds cam_renderToFlat's view (black with a blue water plane) under the quad's 0.8
  alpha, while the exe's frame keeps the main view's colours (`$MCSM_DATA/evidence/look4/sbs/ep103_mansion_split_exe_branch_rtt.png`).
  The exe's texture content then is not settled: put before the shown camera at full alpha before the chore, it draws
  black with and without its Render Camera (`look4/oracle/mansion_rtt3.txt`), while
  [materials](../formats/telltale/visual/materials.md) "Render" records cam_renderToFlat's picture at 7.18–7.52 s.
  The quad's local and world positions equal GameApp.exe's to 1e-4 at every frame of 7.0–7.47 s
  (`$MCSM_DATA/evidence/look4/oracle/mansion.log`, `look4/mansion_port_probe.txt`); it rises 0.6 m in the 31 ms after
  7.205 s and frames a frame apart differ by half a screen. A headless plan of this moment needs the frames before the
  chore built (`route_plan --build-from`): the chore clears the Render Camera from its first frame and a builder that
  never saw the camera draws only the clear colour.
- Ep101 Temple Hub Night's cross-fade at `cs_buildShelter_6` 19.75 s, where the frame is cam_crossFadeB's render
  texture alone, matches the exe's frame but for a shift of about a pixel up and left of the whole picture, the
  overlays in place (mean difference 4.3 levels unshifted, 3.1 shifted; `$MCSM_DATA/evidence/exechk/sbs/hub6_1975.png`).
  Recorded, not chased.
- S1's cursor covers GameApp.exe's pixels exactly at four places of a moving mouse and over the treehouse's first
  choice button, in both images ([input](../formats/telltale/engine-api/input.md) "Cursor";
  `$MCSM_DATA/evidence/exechk/sbs/cursor_move1.png`, `cursor_hover.png`). Open: with bars the exe's cursor 0 is a
  fraction of the whole window and the port's of the 16:9 render area. A script's `CursorSetPos` and `CursorGetPos`
  values differ there, as S2's do ([s2](s2.md)). Not looked into: the headless plans of that choice at 22–24 s draw its
  buttons higher than the exe's 4:3 window does and without their labels, which the plan lists (`port/cur7.png`).
- S1's loading screen: S1 sessions bind `OverlayShow` and `OverlayShowLoadingScreen` as S2's do and `_system.lua`'s
  show at each Lua state's start and the scene open's hide run the loading screen's fade
  ([s2/overlays](../formats/s2/overlays.md) "S1"). GameApp.exe's render thread steps that fade on the wall clock, also
  through the load: after Ep107 Lab Interior's debug start it shows full black and the spinner beside the save
  indicator (`$MCSM_DATA/evidence/s1fix/sbs/e107_lab_saveicon_fix.png`). The port steps it at the frame's time with no
  load time: at 1/30 s the black reaches 0.27 and is gone 0.4 s after the start (`$MCSM_DATA/evidence/s1open/d1/`),
  S2's wall-clock difference.
- Checkpoints of Ep101–Ep105 at the exe's fixed 1/30 s (`$MCSM_DATA/evidence/s1fix/sbs/`, `metrics15.txt`;
  light traces in `$MCSM_DATA/evidence/s1open/light/`): Town Fair Hall's `cs_kickedOut_1` matches with the glow
  mask's MAX pass (`$MCSM_DATA/evidence/glowmax/sbs/e101_hall_14.97_wall_zoom.png`); Farlands Swamp, Forest Cave
  and the Nether Transition's lava tunnel match once the exe's idle times are set
  ([Q-ep104-flash-idle-phase](../quirks/Q-ep104-flash-idle-phase.md)). Open:
  - Magnus Courtyard `cs_enterAxel_3` 14.8 s is lit otherwise although every light agent equals the exe's; not traced
    further.
  - Ep104 Forest Chasm's beam glow (`amb_transitionStageTwo_1` 2.07 s): with the MAX pass the frame's mean is 83.9
    against the exe's 87.8 (`$MCSM_DATA/evidence/glowmax/sbs/e104_chasm_44.97_full.png`) and the ground under the
    beam stays about 11 levels darker and softer than the exe's (`e104_chasm_44.97_ground_zoom.png`).
- The tutorial notification's icon and the choice timer's masks drew in every replay of the owner's Ep101 route of
  2026-11-29 (`$MCSM_DATA/runs/20261129-192914`, side-by-sides in `$MCSM_DATA/evidence/s1ui/`). Their cause is taken
  to be the codec's row order (at 202.65 s the rows the UI isolate got were in another order than the builder's,
  `route_plan --replica --codec --build-from=0`). Not checked: the fix on those two frames. The exe's timer frame is of
  the treehouse's first choice at another time of its timer.
- S2 episodes cooked with `cooked/runtime` (104 of Ep201's meshes) draw those meshes pulled instead of from their
  records: not looked at yet.
